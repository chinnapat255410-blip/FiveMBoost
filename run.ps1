# FiveM Boost launcher:  irm https://raw.githubusercontent.com/chinnapat255410-blip/FiveMBoost/main/run.ps1 | iex
& {
    $ErrorActionPreference = 'Stop'
    $base = 'https://raw.githubusercontent.com/chinnapat255410-blip/FiveMBoost/main'
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $dir = Join-Path $env:LOCALAPPDATA 'FiveMBoost'
        $null = New-Item -ItemType Directory $dir -Force
        $file = Join-Path $dir 'FiveMBoost.ps1'
        Write-Host 'Downloading FiveM Boost...'
        Invoke-WebRequest "$base/FiveMBoost.ps1" -OutFile "$file.new" -UseBasicParsing
        $err = $null
        $null = [Management.Automation.Language.Parser]::ParseFile("$file.new", [ref]$null, [ref]$err)
        if ($err.Count -or -not (Select-String -LiteralPath "$file.new" -Pattern 'FiveM Boost' -Quiet)) { throw 'Downloaded file is incomplete. Please run the command again.' }
        Move-Item "$file.new" $file -Force
        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$file`""
        Write-Host 'Started. Press Yes if Windows asks for permission.'
    } catch { Write-Host "FiveM Boost failed: $($_.Exception.Message)" -ForegroundColor Red }
}