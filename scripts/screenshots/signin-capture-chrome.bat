@echo off
REM Open the CAPTURE profile with NO debug port, so Google will let you sign in.
REM
REM Why this exists (2026-12-07):
REM
REM   Google refuses OAuth in a browser started with --remote-debugging-port -
REM   "Couldn't sign you in / This browser or app may not be secure". That is
REM   the flag start-capture-chrome.bat sets, so signing in to anything that
REM   authenticates THROUGH Google (HCP Terraform, for one) fails in it.
REM
REM   The block is on the sign-in FLOW, not on an existing session, and the
REM   HCP session cookie is persistent. So: sign in here with the port off,
REM   close this window, then reopen with start-capture-chrome.bat. The
REM   session is still there and captures attach as usual.
REM
REM Usage:
REM   1. Close every capture Chrome window first - same profile, two processes
REM      is how a profile gets locked and a sign-in silently lands nowhere.
REM   2. Run this. Sign in to HCP Terraform (and anything else that needs it).
REM   3. Close it.
REM   4. Run start-capture-chrome.bat.

setlocal
set "PROFILE=%~dp0..\..\playwright_profile"
set "CHROME=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" set "CHROME=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" set "CHROME=%LocalAppData%\Google\Chrome\Application\chrome.exe"

if not exist "%CHROME%" (
  echo Could not find chrome.exe. Set CHROME by hand in this script.
  exit /b 1
)

echo Opening the capture profile with NO debug port.
echo Sign in to HCP Terraform, then CLOSE this window and run
echo start-capture-chrome.bat.

start "" "%CHROME%" ^
  --user-data-dir="%PROFILE%" ^
  --no-first-run ^
  --no-default-browser-check ^
  https://app.terraform.io/session

endlocal
