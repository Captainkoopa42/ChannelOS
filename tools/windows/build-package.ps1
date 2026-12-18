$ErrorActionPreference = "Stop"

$Repository = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $Repository

Write-Host "Preparing the isolated ChannelOS packaging environment..."

$PackagingPython = Join-Path $Repository ".package-venv\Scripts\python.exe"
if (-not (Test-Path $PackagingPython)) {
    $ExistingPython = Join-Path $Repository ".venv\Scripts\python.exe"
    if (Test-Path $ExistingPython) {
        Write-Host "Using the existing ChannelOS Python to create the package environment."
        & $ExistingPython -m venv .package-venv
    }
    else {
        Write-Host "No existing ChannelOS environment was found; using Python 3.12."
        py -3.12 -m venv .package-venv
    }
}

if (-not (Test-Path $PackagingPython)) {
    throw "The packaging environment could not be created. Install Python 3.12 or restore .venv, then try again."
}

Write-Host "Packaging Python:"
& $PackagingPython --version

& $PackagingPython -m pip install --upgrade pip
if ($LASTEXITCODE -ne 0) {
    throw "Could not update pip in the packaging environment."
}

& $PackagingPython -m pip install -r .\packaging\windows\requirements-build.txt
if ($LASTEXITCODE -ne 0) {
    throw "Could not install the locked Windows packaging requirements."
}

& $PackagingPython -m pip install -e . --no-deps
if ($LASTEXITCODE -ne 0) {
    throw "Could not install ChannelOS into the packaging environment."
}

Write-Host "Running the complete automated test suite..."
& $PackagingPython -m pytest -q
if ($LASTEXITCODE -ne 0) {
    throw "The automated tests failed. The package was not built."
}

Write-Host "Building and auditing ChannelOS for Windows x64..."
& $PackagingPython .\tools\windows\package_windows.py
if ($LASTEXITCODE -ne 0) {
    throw "The Windows package build or audit failed."
}

Write-Host ""
Write-Host "Package created in:"
Write-Host (Join-Path $Repository "dist\windows")
Write-Host ""
Write-Host "To run the beta:"
$Version = & $PackagingPython -c "from tools.windows.package_windows import RELEASE_LABEL; print(RELEASE_LABEL)"
Write-Host "1. Extract ChannelOS-$Version-windows-x64.zip."
Write-Host "2. Open the extracted ChannelOS folder."
Write-Host "3. Double-click ChannelOS.exe."
Write-Host "This is a portable build, so it does not add a Start-menu shortcut."
