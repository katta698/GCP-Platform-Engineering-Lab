/*
 * Week 02 — Keyless CI.
 *
 * The usual Google Cloud CI failure — a service account key in a file or a CI
 * variable — is already impossible in this organization, and nobody here decided
 * that. Every organization created on or after 3 May 2024 inherits Google's
 * security baseline, and this one arrived with disableServiceAccountKeyCreation
 * and disableServiceAccountKeyUpload already enforced.
 *
 * So this week does not ban the shortcut. It builds the only path the platform
 * left open: HCP Terraform mints an OIDC token per run, Google's Security Token
 * Service exchanges it for a federated token, and that token impersonates a
 * service account for the length of the run. Nothing is ever written to disk,
 * and there is no key to leak because there is no key.
 */

# ---------------------------------------------------------------------------
# APIs
#
# sts is the exchange endpoint, iamcredentials mints the impersonated token, iam
# owns the pool itself. Each is a distinct call in one run, and missing any of
# the three fails in a different place.
# ---------------------------------------------------------------------------

resource "google_project_service" "wif" {
  for_each = toset([
    "iam.googleapis.com",
    "sts.googleapis.com",
    "iamcredentials.googleapis.com",
    "cloudresourcemanager.googleapis.com",
  ])

  project = var.seed_project_id
  service = each.value

  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# The pool and its provider
# ---------------------------------------------------------------------------

resource "google_iam_workload_identity_pool" "hcp" {
  project                   = var.seed_project_id
  workload_identity_pool_id = "hcp-terraform"
  display_name              = "HCP Terraform"
  description               = "Federated identity for Terraform runs. Created Week 02."

  depends_on = [google_project_service.wif]
}

resource "google_iam_workload_identity_pool_provider" "hcp" {
  project                            = var.seed_project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.hcp.workload_identity_pool_id
  workload_identity_pool_provider_id = "hcp-terraform-oidc"
  display_name                       = "HCP Terraform OIDC"

  oidc {
    issuer_uri = "https://app.terraform.io"
  }

  # No allowed_audiences. Left unset, Google accepts its own default audience —
  # the provider's full resource name — which is exactly what HCP sends unless
  # TFC_GCP_WORKLOAD_IDENTITY_AUDIENCE overrides it. Setting it by hand here
  # would only create a second place for the two ends to disagree.

  attribute_mapping = {
    "google.subject"                        = "assertion.sub"
    "attribute.terraform_organization_name" = "assertion.terraform_organization_name"
    "attribute.terraform_project_name"      = "assertion.terraform_project_name"
    "attribute.terraform_workspace_name"    = "assertion.terraform_workspace_name"
    "attribute.terraform_run_phase"         = "assertion.terraform_run_phase"
  }

  # The single most important expression in this week.
  #
  # https://app.terraform.io is a PUBLIC issuer. Every HCP Terraform user on
  # earth holds a validly signed token from it. Without this condition, the only
  # thing standing between any of them and this organization is that they have
  # not guessed the provider's resource name — which is not a secret, and is
  # printed in plan output.
  #
  # Three claims, narrowing in turn: the HCP organization, the project inside it,
  # and the workspace naming prefix. The AWS lab's workspaces live in the same
  # HCP organization and carry tokens from the same issuer; the project and
  # prefix checks are what keep them out.
  attribute_condition = join(" && ", [
    "assertion.terraform_organization_name == \"${var.hcp_organization}\"",
    "assertion.terraform_project_name == \"${var.hcp_project_name}\"",
    "assertion.terraform_workspace_name.startsWith(\"${var.workspace_prefix}\")",
  ])
}

# ---------------------------------------------------------------------------
# Two service accounts, split by run phase
#
# HCP names the plan and apply identities separately
# (TFC_GCP_PLAN_SERVICE_ACCOUNT_EMAIL / TFC_GCP_APPLY_SERVICE_ACCOUNT_EMAIL), and
# the token carries a terraform_run_phase claim saying which one is running. So
# the split is enforced by Google at token exchange, not by convention: a
# speculative plan on a pull request cannot mutate anything, because the identity
# it is able to assume holds no role that can.
# ---------------------------------------------------------------------------

resource "google_service_account" "plan" {
  project      = var.seed_project_id
  account_id   = "tf-plan"
  display_name = "Terraform plan (read-only)"
  description  = "Assumed by HCP Terraform during the plan phase. Holds read roles only."

  depends_on = [google_project_service.wif]
}

resource "google_service_account" "apply" {
  project      = var.seed_project_id
  account_id   = "tf-apply"
  display_name = "Terraform apply"
  description  = "Assumed by HCP Terraform during the apply phase."

  depends_on = [google_project_service.wif]
}

# Who may impersonate which. The principalSet is scoped to the run phase
# attribute, so an apply-phase token cannot assume the plan account or the
# reverse — the binding simply does not match.
#
# These two bindings are the ones at risk from the baseline's domain-restricted
# sharing constraint (iam.allowedPolicyMemberDomains), which applies to
# principalSet:// members and not only to users and groups. If an apply fails
# here, that is why; see the README.
resource "google_service_account_iam_member" "plan_federation" {
  service_account_id = google_service_account.plan.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.hcp.name}/attribute.terraform_run_phase/plan"
}

resource "google_service_account_iam_member" "apply_federation" {
  service_account_id = google_service_account.apply.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.hcp.name}/attribute.terraform_run_phase/apply"
}

# ---------------------------------------------------------------------------
# What each identity may do
#
# Granted at the organization because that is the narrowest scope that works:
# folders and projects are created as children of the org, so a folder-scoped
# grant cannot create the folder it would be scoped to.
# ---------------------------------------------------------------------------

# Read-only, and narrow.
#
# roles/viewer was here first, on the reasoning that a plan only reads, so
# breadth costs nothing. That reasoning is wrong. roles/viewer confers
# storage.legacyObjectReader on every bucket, which makes this not "read the
# hierarchy" but "read every object in every project in the organization,
# including projects that do not exist yet" — reachable by any HCP workspace that
# satisfies the attribute condition above. Google's guidance is not to grant
# basic roles in production at all; they carry thousands of permissions across
# every service.
#   https://docs.cloud.google.com/storage/docs/access-control/iam-roles
#   https://docs.cloud.google.com/iam/docs/choose-predefined-roles
#
# roles/browser stays, and the note that earned it stays with it: roles/viewer
# does not include resourcemanager.folders.get. Basic roles predate the resource
# hierarchy and describe a project's contents, not the structure a project hangs
# from — so an organization-level grant of viewer inherits downward and still
# cannot read a folder. Measured, not assumed: a remote plan of Week 01 failed on
# exactly that permission.
#
# The rest is what a refresh of this lab's resources actually reads. If a later
# week's plan needs more, add that one role and say which resource needed it.
# Do not reach back for roles/viewer.
resource "google_organization_iam_member" "plan" {
  for_each = toset([
    "roles/browser",                         # folders, projects, the tree itself
    "roles/orgpolicy.policyViewer",          # org policy, Week 03 onward
    "roles/serviceusage.serviceUsageViewer", # google_project_service
    "roles/iam.securityReviewer",            # IAM policies, for drift in bindings
    "roles/iam.workloadIdentityPoolViewer",  # this week's own pool and provider
  ])

  org_id = var.org_id
  role   = each.value
  member = google_service_account.plan.member
}

resource "google_organization_iam_member" "apply" {
  for_each = toset([
    # Week 01's hierarchy, and every folder a later week adds.
    "roles/resourcemanager.folderAdmin",
    "roles/resourcemanager.projectCreator",
    "roles/resourcemanager.projectDeleter",
    # Every project this lab builds enables its own APIs explicitly.
    "roles/serviceusage.serviceUsageAdmin",
    # Later weeks create their own workload service accounts.
    "roles/iam.serviceAccountAdmin",
    # Week 03 writes organization policy. Granted here so that week does not
    # need a second hand-run apply to grant its own permissions.
    "roles/orgpolicy.policyAdmin",
    # Week 11 creates Privileged Access Manager entitlements. The entitlement
    # itself needs this; writing one ALSO needs setIamPolicy on the parent,
    # which is why Week 11 attaches to a folder rather than the organization -
    # folderAdmin above carries it, and organizationAdmin is deliberately
    # absent. An identity that could grant itself anything is the thing this
    # whole arrangement exists to prevent.
    "roles/privilegedaccessmanager.admin",
  ])

  org_id = var.org_id
  role   = each.value
  member = google_service_account.apply.member
}

# ---------------------------------------------------------------------------
# What is deliberately NOT here: the billing account
#
# tf-apply needs roles/billing.user to attach a new project to billing, and the
# billing account sits outside the resource hierarchy, so no organization grant
# reaches it. The obvious move is a google_billing_account_iam_member here. It
# was written, applied, and removed, for two reasons.
#
# The first is mechanical. Managing that binding in this configuration means
# every future run refreshes it, so tf-apply would permanently need
# billing.accounts.getIamPolicy just to plan. Read access to billing IAM, on
# every run, forever, to manage one line.
#
# The second is the real one. That would make tf-apply the manager of roles on
# the billing account it spends against — an identity able to widen its own
# access to money. The separation is worth more than the automation: the grant is
# made once, by a human, out of band, and the CI identity can spend but can never
# change who may spend.
#
# Recorded in the README as a prerequisite. It also cannot be done by the
# organization's own admin: this billing account is owned by the personal
# identity that created it, and granting on it needs roles/billing.admin, which
# katta698@ deliberately does not hold — it has costsManager, which covers
# budgets and nothing else.
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# A lien on the seed project
#
# tf-apply holds roles/resourcemanager.projectDeleter at the organization, which
# includes the seed project — the one holding this pool, this provider, and both
# identities. An apply that deletes it takes the lab's entire authentication
# layer with it, and there is nothing left to authenticate the repair.
#
# The bootstrap already sets prevent_destroy on that project, and that is worth
# having, but it is a Terraform-side guard: it refuses a destroy in that one
# configuration. It says nothing to a gcloud call, a console click, or a
# different configuration running as tf-apply. The guard lives in the state file,
# and the risk lives in the cloud.
#
# A lien is the same idea enforced by Google rather than by Terraform. Deletion
# is refused at the API, whoever asks and however they ask, until the lien is
# removed — which is itself a deliberate act requiring
# resourcemanager.projects.updateLiens.
#
# It belongs in this week rather than the bootstrap because the thing it defends
# against is the identity this week creates.
# ---------------------------------------------------------------------------

resource "google_resource_manager_lien" "seed" {
  parent       = "projects/${var.seed_project_id}"
  restrictions = ["resourcemanager.projects.delete"]

  # Both fields are shown to whoever hits the refusal, so they are written for
  # that person rather than for a change log.
  origin = "week-02-keyless-ci"
  reason = "Holds the workload identity pool and the CI service accounts. Deleting it removes the lab's ability to authenticate anything, including the repair."
}

# ---------------------------------------------------------------------------
# Compute, added for Week 04 — and why it is added HERE
#
# Week 04 builds a Shared VPC. tf-apply could not do any of it: the six roles
# above cover folders, projects, service usage, service accounts and org policy,
# and not one compute permission among them. Four things were missing — create
# the network, enable Shared VPC hosting, write a hierarchical firewall policy,
# and create an instance.
#
# The obvious fix is to grant those in Week 04's own configuration, next to the
# resources that need them. That is the one thing this lab will not do, and the
# reason is the same one that keeps this workspace on local execution and that
# removed the billing binding from it: **an identity must not manage its own
# grants.** A configuration applied by tf-apply that also widens tf-apply is a
# configuration where the CI identity can give itself anything it later decides
# it wants, and no reviewer sees a difference between that and a legitimate
# feature.
#
# So the grants live in the human-run layer, applied from a person's
# credentials, and Week 04 consumes them. This is the two-layer split working,
# not an inconvenience around it. It also means every widening of CI is a
# deliberate, separately-reviewed act rather than a line buried in a week that
# happens to need it.
#
# Scope: folder where a folder will do, organization only where the API gives no
# choice. Stated per role below rather than in one sweeping grant.
# ---------------------------------------------------------------------------

data "google_folders" "root" {
  parent_id = "organizations/${var.org_id}"
}

locals {
  platform_folder = one([
    for f in data.google_folders.root.folders : f.name
    if f.display_name == "platform"
  ])
  workloads_folder = one([
    for f in data.google_folders.root.folders : f.name
    if f.display_name == "workloads"
  ])
}

# The network itself lives in the network hub project, which sits under
# platform. Scoping here rather than at the organization means a compromised or
# mistaken CI run cannot rewrite networking in projects this lab does not own —
# including projects that do not exist yet, which is the reach that made
# roles/viewer unacceptable for the plan identity.
resource "google_folder_iam_member" "apply_network_admin" {
  folder = local.platform_folder
  role   = "roles/compute.networkAdmin"
  member = google_service_account.apply.member
}

# Cloud DNS zones live in the network hub project, under platform, for the same
# reason the network does. Added after Week 17: every compute resource in that
# week applied cleanly and every `google_dns_managed_zone` came back
# `Error 403: Forbidden, forbidden` with an EMPTY detail - no message naming a
# permission, no principal, nothing to search for. The grants above cover
# compute and stop there, so the week could not be built by CI at all and was
# built by hand instead.
#
# roles/dns.admin is the narrowest predefined role that can create a zone:
# dns.reader is read-only and dns.peer only authorises being a peering target.
#
# THE PLAN IDENTITY NEEDS ITS OWN DNS READ, and that is the whole lesson here.
# Granting apply alone produced a zone that could be created and then never
# refreshed: every subsequent plan died on
#
#   Error when reading or editing DNSManagedZone ".../wk17-private":
#   googleapi: Error 403: Forbidden, forbidden
#
# with an empty detail field naming neither a permission nor a principal. The
# reason is the split above - plans run as tf-plan, applies as tf-apply - so a
# capability added to one half of that pair works exactly once. Compute already
# had both halves (compute.viewer for plan, the admin roles for apply); DNS had
# neither, and adding only the admin side reproduced the same 403 at project
# scope as at folder scope, which is how the split was identified.
resource "google_project_iam_member" "apply_dns_admin" {
  project = var.network_hub_project_id
  role    = "roles/dns.admin"
  member  = google_service_account.apply.member
}

# roles/dns.reader, not dns.admin: a plan reads and must never be able to write.
# This mirrors compute.viewer for the same identity.
resource "google_project_iam_member" "plan_dns_reader" {
  project = var.network_hub_project_id
  role    = "roles/dns.reader"
  member  = google_service_account.plan.member
}

# Instances are created in service projects under workloads, never in platform.
# The split is the point of the Week 01 hierarchy: the thing that runs workloads
# and the thing that runs the platform are different blast radii.
resource "google_folder_iam_member" "apply_instance_admin" {
  folder = local.workloads_folder
  role   = "roles/compute.instanceAdmin.v1"
  member = google_service_account.apply.member
}

# Service projects are created under workloads and attached to the host project
# under platform, so the attaching identity needs to be able to act on both.
resource "google_folder_iam_member" "apply_workloads_network_admin" {
  folder = local.workloads_folder
  role   = "roles/compute.networkAdmin"
  member = google_service_account.apply.member
}

# roles/compute.xpnAdmin CANNOT be narrowed the way the three above were, and
# that is worth stating rather than glossing. Enabling a project as a Shared VPC
# host, and attaching service projects to it, are organization-level operations;
# Google defines the role at the organization or folder and the host-enablement
# call is checked at the organization. Granting it at a folder does not work for
# the enablement step.
#
# So this one grant is genuinely org-wide, and it is the widest permission this
# lab has given CI. It permits designating any project in the organization as a
# Shared VPC host and attaching any project to it. It does not permit creating
# or changing the networks themselves — that is networkAdmin, scoped above.
resource "google_organization_iam_member" "apply_xpn_admin" {
  org_id = var.org_id
  role   = "roles/compute.xpnAdmin"
  member = google_service_account.apply.member
}

# Hierarchical firewall policies attach to organization and folder nodes, so the
# role that administers them is defined at the organization. Same shape as
# orgpolicy.policyAdmin, which Week 03 needed for the same structural reason:
# the resource being managed is the hierarchy itself.
resource "google_organization_iam_member" "apply_org_security_policy_admin" {
  org_id = var.org_id
  role   = "roles/compute.orgSecurityPolicyAdmin"
  member = google_service_account.apply.member
}

# The plan identity needs to READ every one of the above, or a refresh fails the
# way Week 01's did on resourcemanager.folders.get — a plan that cannot see a
# resource reports it as needing creation, which is how a plan proposes to
# rebuild something that already exists.
#
# roles/compute.viewer, not roles/viewer. The distinction is the one this file
# already argues at length: a compute-scoped read role reads compute, where a
# basic role reads every object in every bucket in the organization.
resource "google_folder_iam_member" "plan_compute_viewer" {
  for_each = toset([local.platform_folder, local.workloads_folder])

  folder = each.value
  role   = "roles/compute.viewer"
  member = google_service_account.plan.member
}

# Shared VPC host and attachment state is read at the organization, not at the
# folder, so the plan identity needs the org-level read counterpart to
# xpnAdmin. roles/compute.xpnAdmin has no read-only sibling that covers it;
# compute.networkViewer at the organization is the narrowest thing that does,
# and it confers reading network configuration only.
resource "google_organization_iam_member" "plan_network_viewer" {
  org_id = var.org_id
  role   = "roles/compute.networkViewer"
  member = google_service_account.plan.member
}

# ---------------------------------------------------------------------------
# Quota project consumers, added for Week 04
#
# A hierarchical firewall policy hangs off a folder and is owned by no project.
# The Compute API is client-based, so it attributes the call to the CALLER's
# quota project — and with none set it fails with
# "Error 404: The resource 'projects/null' was not found", which reads like a
# missing resource rather than a missing header.
#
# The fix is user_project_override plus billing_project on the provider, and the
# consequence is that every call then needs serviceusage.services.use on that
# quota project. Both identities need it: the plan identity refreshes the policy,
# the apply identity writes it.
#
# roles/serviceusage.serviceUsageConsumer is the narrowest role that carries it —
# permission to consume services and quota in one project, and nothing else. Not
# to be confused with serviceUsageAdmin, which tf-apply already holds at the
# organization and which ENABLES services; consuming and enabling are different
# verbs and this is deliberately the smaller one.
# ---------------------------------------------------------------------------

resource "google_project_iam_member" "quota_consumer" {
  for_each = {
    plan  = google_service_account.plan.member
    apply = google_service_account.apply.member
  }

  project = "katta698-gcp-net-hub"
  role    = "roles/serviceusage.serviceUsageConsumer"
  member  = each.value
}

# Attaching a firewall policy to a folder is a DIFFERENT role from creating one,
# and the role names do not signal it. Measured 2026-09-12 by reading both role
# definitions after the association was refused:
#
#   roles/compute.orgSecurityPolicyAdmin    compute.firewallPolicies.create,
#                                           .update, .use  — and NOT
#                                           compute.organizations.setFirewallPolicy
#
#   roles/compute.orgSecurityResourceAdmin  compute.organizations.setFirewallPolicy,
#                                           compute.organizations.listAssociations
#
# So tf-apply could create the policy and could not attach it. That split is
# reasonable once stated — a policy attached to nothing is inert, so attachment
# is the act that actually changes behaviour — but nothing in the names says so,
# and the error names a permission without naming a role that grants it.
#
# Granted at the workloads folder rather than the organization: this identity
# should be able to attach policies to the branch that holds workloads, not to
# the organization root, where an association governs every project including
# the platform projects that run the lab itself.
resource "google_folder_iam_member" "apply_folder_security_resource_admin" {
  folder = local.workloads_folder
  role   = "roles/compute.orgSecurityResourceAdmin"
  member = google_service_account.apply.member
}

# ---------------------------------------------------------------------------
# Tag administration, added for Week 05
#
# Week 05 creates an organization-level tag key and its permitted values. Tags
# are IAM-controlled resources — that is the whole difference between a tag and
# a label, and the reason an organization policy can condition on one and not
# the other — so creating them needs a role tf-apply did not hold.
#
# Granted at the organization because a tag key defined at a folder is not
# visible above it, and this key is meant to be bindable anywhere in the
# hierarchy.
#
# Here rather than in Week 05 for the reason this file has argued twice before:
# an identity must not manage its own grants. Week 04 needed the same treatment
# for compute, and the pattern is now the norm rather than the exception — a new
# week that CI cannot yet perform is a signal to widen CI deliberately, in the
# human-run layer, not to quietly add a binding next to the resource that needs
# it.
# ---------------------------------------------------------------------------

resource "google_organization_iam_member" "apply_tag_admin" {
  org_id = var.org_id
  role   = "roles/resourcemanager.tagAdmin"
  member = google_service_account.apply.member
}

# tagAdmin creates tag keys and values. It does NOT bind them to anything —
# roles/resourcemanager.tagAdmin carries no tagValueBindings.create, and
# roles/resourcemanager.tagUser does. Confirmed 2026-09-19 by reading both role
# definitions after the binding was refused with a bare
# "Error 403: The caller does not have permission", which names neither the
# permission nor a role.
#
# The same split Week 04 hit with firewall policies: creating the thing and
# attaching the thing are separately authorised, and the role names do not say
# so. It is defensible — a tag value that is bound to nothing changes no
# behaviour, so binding is the act with consequences — but it is discovered
# rather than read.
resource "google_organization_iam_member" "apply_tag_user" {
  org_id = var.org_id
  role   = "roles/resourcemanager.tagUser"
  member = google_service_account.apply.member
}

# The read counterpart. A plan that cannot see the tag key reports it as needing
# creation, which is how a plan proposes to rebuild something that already
# exists.
resource "google_organization_iam_member" "plan_tag_viewer" {
  org_id = var.org_id
  role   = "roles/resourcemanager.tagViewer"
  member = google_service_account.plan.member
}

# Essential Contacts, added for Week 05.
#
# The factory sets an essential contact on every project it builds, because
# Google sends security bulletins, deprecation notices and suspension warnings
# to Essential Contacts and to nobody else — a project with none is one where
# the notice that something leaked goes to an address that does not exist.
#
# Creating a project does not confer the ability to administer its contacts.
# That surfaced as a bare "Error 403: The caller does not have permission" on
# the contact resource, after the project itself had been created successfully
# by the same identity moments earlier.
resource "google_organization_iam_member" "apply_essential_contacts" {
  org_id = var.org_id
  role   = "roles/essentialcontacts.admin"
  member = google_service_account.apply.member
}

resource "google_organization_iam_member" "plan_essential_contacts" {
  org_id = var.org_id
  role   = "roles/essentialcontacts.viewer"
  member = google_service_account.plan.member
}

# ---------------------------------------------------------------------------
# Cloud Asset Inventory at the organization, added for Week 07
#
# A feed watching the whole organization is created AT the organization, so the
# permission is org-scoped. The failure names neither a permission nor a role —
# "Error 403: Request denied by Cloud IAM. Missing required IAM permission on
# requested scope" — and the two candidate roles were read rather than guessed:
#
#   roles/cloudasset.owner    cloudasset.feeds.create  YES
#   roles/cloudasset.viewer   cloudasset.feeds.create  no
#
# tf-plan gets OWNER here, and that is a deliberate compromise rather than an
# oversight. Every other service in this lab has a read-only role that lets the
# plan identity refresh what apply created. Cloud Asset Inventory does not:
#
#   roles/cloudasset.viewer   cloudasset.feeds.get  no
#   roles/cloudasset.owner    cloudasset.feeds.get  YES
#
# and no other predefined role in the service carries it. A plan cannot read a
# feed without also being able to create, update and delete feeds. Since every
# HCP apply runs a plan first as tf-plan, refusing the grant means the resource
# simply cannot be managed by this pipeline.
#
# So the read-only guarantee holds everywhere except asset feeds, and it is
# written down here rather than discovered later. A custom role is the way out
# if this ever matters more than it does at six resources.
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# IAM deny policies at the organization, added for Week 08
#
# Week 08 writes a deny policy, which needs iam.denypolicies.create. Read out of
# the role definitions rather than guessed, and this time the split IS clean:
#
#   roles/iam.denyAdmin      denypolicies.create  YES   denypolicies.get  YES
#   roles/iam.denyReviewer   denypolicies.create  no    denypolicies.get  YES
#
# So unlike Cloud Asset Inventory in Week 07, the read-only plan identity gets a
# genuinely read-only role here. Worth noting as the counter-example: the gap
# last week was a gap in that service's role design, not a rule about GCP.
# ---------------------------------------------------------------------------

# Custom organization roles, added for Week 08.
#
# The failure was not "cannot create" but "cannot verify whether it already
# exists and must be undeleted" - the provider reads before it writes, so a
# create needs the get too. Deleted custom roles linger for 7 days and can be
# undeleted, which is why that read exists at all.

resource "google_organization_iam_member" "apply_role_admin" {
  org_id = var.org_id
  role   = "roles/iam.organizationRoleAdmin"
  member = google_service_account.apply.member
}

resource "google_organization_iam_member" "plan_role_viewer" {
  org_id = var.org_id
  role   = "roles/iam.organizationRoleViewer"
  member = google_service_account.plan.member
}

resource "google_organization_iam_member" "apply_deny_admin" {
  org_id = var.org_id
  role   = "roles/iam.denyAdmin"
  member = google_service_account.apply.member
}

resource "google_organization_iam_member" "plan_deny_reviewer" {
  org_id = var.org_id
  role   = "roles/iam.denyReviewer"
  member = google_service_account.plan.member
}

resource "google_organization_iam_member" "apply_asset_owner" {
  org_id = var.org_id
  role   = "roles/cloudasset.owner"
  member = google_service_account.apply.member
}

# Week 08 replaced this. It was roles/cloudasset.owner, which was the only
# predefined role carrying cloudasset.feeds.get and therefore also handed the
# read-only identity create, update and delete. The custom role created in
# week-08-iam-deny carries the two permissions a plan actually uses.
#
# The cost of this, so nobody is surprised later: a custom role does not track
# Google. If reading a feed ever needs a third permission, a predefined role
# would gain it silently and this one will fail a plan until someone adds it.
resource "google_organization_iam_member" "plan_asset_reader" {
  org_id = var.org_id
  role   = "organizations/${var.org_id}/roles/tfPlanAssetReader"
  member = google_service_account.plan.member
}

# ---------------------------------------------------------------------------
# BigQuery in the logging project, added for Week 06
#
# Week 06 creates the datasets that Cloud Billing exports into. tf-apply could
# create the project in Week 01 and could not create a dataset inside it —
# "User does not have bigquery.datasets.create permission" — which is the same
# shape as Week 05's essential contacts: creating a container confers nothing
# over what goes in it.
#
# Scoped to the ONE project rather than the platform folder. The logging project
# is where this lab's analytical data lands by design, and a folder-level grant
# would also reach the network hub and the security project, neither of which
# has any reason to hold BigQuery data. Week 07's asset inventory export lands
# in the same project, so this covers it without widening again.
# ---------------------------------------------------------------------------

resource "google_project_iam_member" "apply_bigquery_admin" {
  project = "katta698-gcp-logging"
  role    = "roles/bigquery.admin"
  member  = google_service_account.apply.member
}

resource "google_project_iam_member" "plan_bigquery_viewer" {
  project = "katta698-gcp-logging"
  role    = "roles/bigquery.metadataViewer"
  member  = google_service_account.plan.member
}

# Pub/Sub, same project, same reasoning. The budget publishes into a topic there.
resource "google_project_iam_member" "apply_pubsub_admin" {
  project = "katta698-gcp-logging"
  role    = "roles/pubsub.admin"
  member  = google_service_account.apply.member
}

resource "google_project_iam_member" "plan_pubsub_viewer" {
  project = "katta698-gcp-logging"
  role    = "roles/pubsub.viewer"
  member  = google_service_account.plan.member
}

# ---------------------------------------------------------------------------
# Cloud KMS, Secret Manager and Pub/Sub in the security project, added for
# Week 12
#
# Week 01 created katta698-gcp-security and enabled cloudkms and secretmanager
# on it. Enabling an API is not holding a permission - the same distinction
# Week 11 hit with Privileged Access Manager - so tf-apply could enable those
# two services three months ago and still cannot create a key ring today.
#
# Scoped to the ONE project, not the platform folder. A folder-level grant would
# also reach the network hub and the logging project; neither has any reason to
# hold a key or a secret. The security project exists precisely so that key
# custody is separable from the workloads that consume it, and a folder grant
# would undo that in one line.
#
# cloudkms.admin is the widest of these and deserves naming: it carries
# cryptoKeys.setIamPolicy, so tf-apply can decide who may encrypt and decrypt
# with any key in this project. That is unavoidable for a pipeline that creates
# CMEK keys - the Secret Manager service agent's grant on the key has to be
# written by something - but it does mean the key's access list is only as
# controlled as the pipeline is. It does NOT carry the crypto operations
# themselves: cloudkms.admin cannot encrypt or decrypt.
# ---------------------------------------------------------------------------

resource "google_project_iam_member" "apply_kms_admin" {
  project = "katta698-gcp-security"
  role    = "roles/cloudkms.admin"
  member  = google_service_account.apply.member
}

resource "google_project_iam_member" "apply_secretmanager_admin" {
  project = "katta698-gcp-security"
  role    = "roles/secretmanager.admin"
  member  = google_service_account.apply.member
}

resource "google_project_iam_member" "apply_security_pubsub_admin" {
  project = "katta698-gcp-security"
  role    = "roles/pubsub.admin"
  member  = google_service_account.apply.member
}

# Week 12 enables pubsub.googleapis.com on this project, and creating the Secret
# Manager service agent is also a Service Usage call
# (services.generateServiceIdentity) rather than an IAM one.
resource "google_project_iam_member" "apply_security_serviceusage_admin" {
  project = "katta698-gcp-security"
  role    = "roles/serviceusage.serviceUsageAdmin"
  member  = google_service_account.apply.member
}

# Read access for tf-plan, and this is not symmetry for its own sake. Week 10
# established that `Refreshing state...` runs as the PLAN identity, so a plan
# identity that cannot read a key ring makes the whole configuration
# unmanageable regardless of what tf-apply holds.
#
# secretmanager.viewer reads a secret's METADATA - labels, replication, rotation
# schedule, the list of versions - and deliberately not its payload. Reading the
# value needs secretmanager.secretAccessor, which neither pipeline identity
# holds and neither needs: Terraform manages the secret, it never consumes it.
resource "google_project_iam_member" "plan_kms_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/cloudkms.viewer"
  member  = google_service_account.plan.member
}

resource "google_project_iam_member" "plan_secretmanager_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/secretmanager.viewer"
  member  = google_service_account.plan.member
}

resource "google_project_iam_member" "plan_security_pubsub_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/pubsub.viewer"
  member  = google_service_account.plan.member
}

resource "google_project_iam_member" "plan_security_serviceusage_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/serviceusage.serviceUsageViewer"
  member  = google_service_account.plan.member
}

# ---------------------------------------------------------------------------
# The rotator's deployment surface, added for Week 12 stage 2
#
# Week 12 deploys a Cloud Functions gen2 rotator triggered by the secret's
# rotation topic. Gen2 is Cloud Run plus Eventarc plus a Cloud Build step, so
# the grants are wider than the function's thirty lines of Python suggest - and
# that gap between "small function" and "large deployment surface" is worth
# knowing before choosing the mechanism.
#
# projectIamAdmin is the one that deserves an argument rather than a note.
# Eventarc refuses to create a trigger until the trigger's service account
# holds roles/eventarc.eventReceiver, and that role is only grantable at the
# PROJECT level - there is no narrower scope for it. So a pipeline that deploys
# an Eventarc trigger must be able to write project IAM, which means tf-apply
# can now grant any role on the security project to any principal.
#
# Consistent with the existing posture rather than a departure from it:
# tf-apply already holds folderAdmin (setIamPolicy on folders) and, above,
# cloudkms.admin (setIamPolicy on keys). It is still the widest grant this
# project carries, and the narrower alternative - granting eventReceiver once by
# hand and keeping it out of Terraform - was rejected because an out-of-band
# grant that nothing reconciles is how a permission outlives its reason.
# ---------------------------------------------------------------------------

resource "google_project_iam_member" "apply_security_project_iam_admin" {
  project = "katta698-gcp-security"
  role    = "roles/resourcemanager.projectIamAdmin"
  member  = google_service_account.apply.member
}

resource "google_project_iam_member" "apply_security_sa_admin" {
  project = "katta698-gcp-security"
  role    = "roles/iam.serviceAccountAdmin"
  member  = google_service_account.apply.member
}

# Attaching a service account to a function or an Eventarc trigger is
# actAs, not create - a separate role, and the one most often missing.
resource "google_project_iam_member" "apply_security_sa_user" {
  project = "katta698-gcp-security"
  role    = "roles/iam.serviceAccountUser"
  member  = google_service_account.apply.member
}

resource "google_project_iam_member" "apply_security_functions_admin" {
  project = "katta698-gcp-security"
  role    = "roles/cloudfunctions.admin"
  member  = google_service_account.apply.member
}

# Gen2 functions ARE Cloud Run services. cloudfunctions.admin manages the
# function resource; the underlying service is Cloud Run's.
resource "google_project_iam_member" "apply_security_run_admin" {
  project = "katta698-gcp-security"
  role    = "roles/run.admin"
  member  = google_service_account.apply.member
}

resource "google_project_iam_member" "apply_security_eventarc_admin" {
  project = "katta698-gcp-security"
  role    = "roles/eventarc.admin"
  member  = google_service_account.apply.member
}

# The source bucket for the function's code.
resource "google_project_iam_member" "apply_security_storage_admin" {
  project = "katta698-gcp-security"
  role    = "roles/storage.admin"
  member  = google_service_account.apply.member
}

# Deliberately NOT granted: artifactregistry. Cloud Build creates the function's
# image repository as its own service agent, not as the caller. If the apply
# fails asking for it, that is a finding to record rather than a grant to
# pre-emptively add - the lab's standing habit of granting what is actually
# needed instead of what might be.

# Read side for tf-plan. Refresh runs as the plan identity (Week 10), so every
# resource above needs a corresponding read or the configuration becomes
# unmanageable regardless of what tf-apply holds.
resource "google_project_iam_member" "plan_security_functions_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/cloudfunctions.viewer"
  member  = google_service_account.plan.member
}

resource "google_project_iam_member" "plan_security_run_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/run.viewer"
  member  = google_service_account.plan.member
}

resource "google_project_iam_member" "plan_security_eventarc_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/eventarc.viewer"
  member  = google_service_account.plan.member
}

resource "google_project_iam_member" "plan_security_sa_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/iam.serviceAccountViewer"
  member  = google_service_account.plan.member
}

# bucketViewer rather than objectViewer: refreshing a bucket needs
# storage.buckets.get, which objectViewer does not carry.
#
# NOT legacyBucketReader, which was the first attempt and failed the apply with
# "Role roles/storage.legacyBucketReader is not supported for this resource."
# The legacy* storage roles are BUCKET-scoped and cannot be granted on a
# project at all. bucketViewer is the project-grantable role, and it carries
# exactly storage.buckets.get and storage.buckets.list - nothing about objects.
resource "google_project_iam_member" "plan_security_bucket_reader" {
  project = "katta698-gcp-security"
  role    = "roles/storage.bucketViewer"
  member  = google_service_account.plan.member
}

resource "google_project_iam_member" "plan_security_object_viewer" {
  project = "katta698-gcp-security"
  role    = "roles/storage.objectViewer"
  member  = google_service_account.plan.member
}

# Reading the project's own IAM policy, which the eventReceiver binding's
# refresh requires. securityReviewer is read-only by construction.
resource "google_project_iam_member" "plan_security_reviewer" {
  project = "katta698-gcp-security"
  role    = "roles/iam.securityReviewer"
  member  = google_service_account.plan.member
}

# The quota-project cascade, added for Week 12 — and this is Week 04 repeating
# itself almost exactly.
#
# Week 12 sets user_project_override + billing_project on its provider, because
# without an explicit quota project Google attributes every call to the project
# owning the CREDENTIALS (the seed project) rather than the project the resource
# lives in. Naming a quota project then requires permission to USE that project:
#
#   Caller does not have required permission to use project
#   katta698-gcp-security. Grant the caller the
#   roles/serviceusage.serviceUsageConsumer role
#
# Both identities, not just tf-apply. The failure above arrived during the PLAN
# phase, which runs as tf-plan — and serviceUsageViewer does not carry
# serviceusage.services.use. Week 10's lesson again: refresh runs as the plan
# identity, so every quota project needs the plan identity to be able to use it.
#
# Week 04 granted exactly this pair on katta698-gcp-net-hub for the same reason.
# Expect one of these per project that ever becomes a quota project.
resource "google_project_iam_member" "apply_security_serviceusage_consumer" {
  project = "katta698-gcp-security"
  role    = "roles/serviceusage.serviceUsageConsumer"
  member  = google_service_account.apply.member
}

resource "google_project_iam_member" "plan_security_serviceusage_consumer" {
  project = "katta698-gcp-security"
  role    = "roles/serviceusage.serviceUsageConsumer"
  member  = google_service_account.plan.member
}

# Week 13 puts firewall rules and probe VMs in the network hub project.
# networkAdmin covers networks, routers and VPN but not firewall writes or
# instance creation; Week 04 granted instanceAdmin on workloads, not platform.
resource "google_folder_iam_member" "apply_platform_security_admin" {
  folder = local.platform_folder
  role   = "roles/compute.securityAdmin"
  member = google_service_account.apply.member
}

resource "google_folder_iam_member" "apply_platform_instance_admin" {
  folder = local.platform_folder
  role   = "roles/compute.instanceAdmin.v1"
  member = google_service_account.apply.member
}
