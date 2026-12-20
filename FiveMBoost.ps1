# FiveM Boost - Windows 10 / 11 tuning for FiveM, chosen per hardware.
# Everything runs inside Windows. Every setting changed is backed up first and can be restored.
param(
    [switch]$SelfTest,
    [string]$Shot,
    [string]$DataDir = (Join-Path $env:LOCALAPPDATA 'FiveMBoost')
)
$ErrorActionPreference = 'Stop'

$PLAN_BALANCED = '381b4222-f694-41f0-9685-ff5bb260df2e'
$PLAN_HIGH     = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$PLAN_SAVER    = 'a1841308-3541-4fab-bc81-f71556f20b4a'
$FIVEM_DIR     = Join-Path $env:LOCALAPPDATA 'FiveM'
$BACKUP_FILE   = Join-Path $DataDir 'backup.json'
$LOG_FILE      = Join-Path $DataDir 'log.txt'

# ---------------------------------------------------------------- hardware
function Resolve-Cpu {
    param([string]$Name, [string]$Vendor, [string]$ProcessorId, [string]$Socket, [int]$Cores, [int]$L3KB)
    $r = [ordered]@{ Vendor = 'Unknown'; Name = $Name; Line = 'ไม่ทราบรุ่น'; Socket = ''; X3D = $false; DualX3D = $false; Hybrid = $false; Ultra = $false }
    $family = 0; $model = 0
    if ($ProcessorId -match '^[0-9A-Fa-f]{16}$') {
        $eax = [Convert]::ToUInt32($ProcessorId.Substring(8), 16)
        $base = ($eax -shr 8) -band 0xF
        $family = $base
        if ($base -eq 0xF) { $family += ($eax -shr 20) -band 0xFF }
        $model = ($eax -shr 4) -band 0xF
        if ($base -eq 0xF -or $base -eq 6) { $model += (($eax -shr 16) -band 0xF) * 16 }
    }
    if ($Vendor -match 'AMD' -or $Name -match 'AMD|Ryzen') {
        $r.Vendor = 'AMD'
        $gen = switch ($family) {
            23 { if ($model -ge 0x30) { 'Zen 2' } else { 'Zen / Zen+' } }
            25 { if ($model -ge 0x60 -or ($model -ge 0x10 -and $model -le 0x1F)) { 'Zen 4' } elseif ($model -ge 0x40 -and $model -le 0x4F) { 'Zen 3+' } else { 'Zen 3' } }
            26 { 'Zen 5' }
            default { '' }
        }
        if ($Socket -match 'AM5') { $r.Socket = 'AM5' }
        elseif ($Socket -match 'AM4') { $r.Socket = 'AM4' }
        elseif ($Socket -match '^(FP|FL|FT)\d') { $r.Socket = "$Socket (โน้ตบุ๊ก)" }
        elseif ($gen -in 'Zen 4', 'Zen 5') { $r.Socket = 'AM5 (ประมาณจากรุ่น)' }
        elseif ($gen) { $r.Socket = 'AM4 (ประมาณจากรุ่น)' }
        $series = if ($r.Socket -match "^AM4" -and $gen -eq "Zen 3") { "5000 " } else { "" }
        $r.Line = ("Ryzen $series$gen").Trim()
        $desktop = $r.Socket -match '^AM[45]'
        if ($Name -match 'X3D') { $r.X3D = $true }
        elseif ($desktop -and (($Cores -le 8 -and $L3KB -ge 96000) -or ($Cores -ge 12 -and $Cores -le 16 -and $L3KB -ge 128000))) { $r.X3D = $true }
        $r.DualX3D = $r.X3D -and $Cores -ge 12
        if ($r.X3D) { $r.Line += ' X3D' }
    }
    elseif ($Vendor -match 'Intel' -or $Name -match 'Intel') {
        $r.Vendor = 'Intel'
        $r.Socket = $Socket
        if ($Name -match 'Ultra\s+([3579])\s*(?:Processor\s*)?(\d{3})?' -or ($family -eq 6 -and $model -in 170, 172, 181, 189, 197, 198, 204)) {
            $r.Ultra = $true; $r.Hybrid = $true
            $r.Line = 'Core Ultra'
            if ($Name -match 'Ultra\s+([3579])') { $r.Line += " $($Matches[1])" }
        }
        elseif ($Name -match 'i([3579])-(\d{4,5})') {
            $num = $Matches[2]; $tier = $Matches[1]
            $g = if ($num.Length -eq 5) { [int]$num.Substring(0, 2) } elseif ($num -match '^1[0-4]') { [int]$num.Substring(0, 2) } else { [int]$num.Substring(0, 1) }
            $r.Line = "Core i$tier Gen $g"
            $r.Hybrid = $g -ge 12 -and $model -in 151, 154, 183, 186, 191
        }
        elseif ($Name -match 'Core(?:\(TM\))?\s+([3579])\s') { $r.Line = "Core $($Matches[1])"; $r.Hybrid = $true }
        elseif ($family -eq 6 -and $model -in 151, 154, 183, 186, 191) { $r.Line = 'Core Gen 12-14'; $r.Hybrid = $true }
        else { $r.Line = 'Core / Intel' }
    }
    if (-not $Name -or $Name -match 'Not Available|^\s*$') { $r.Name = "$($r.Vendor) $(($r.Line -split " Zen")[0]) (Windows ซ่อนชื่อรุ่น)" }
    $r.Name = ($r.Name -replace '\((R|TM|tm)\)', '' -replace '\s+', ' ').Trim()
    [pscustomobject]$r
}

function Resolve-Gpu {
    param([string]$Name, [string]$Pnp)
    $vendor = if ($Pnp -match 'VEN_10DE') { 'NVIDIA' } elseif ($Pnp -match 'VEN_1002') { 'AMD' } elseif ($Pnp -match 'VEN_8086') { 'Intel' } else { '' }
    $line = $vendor; $rank = 0; $hags = $false
    if ($vendor -eq 'NVIDIA') {
        $rank = 3
        if ($Name -match 'RTX\s*(\d{2})\d{2}\b') { $g = [int]$Matches[1]; $line = "RTX $g Series"; $hags = $g -in 40, 50 }
        elseif ($Name -match 'GTX') { $line = 'GTX' }
    }
    elseif ($vendor -eq 'AMD') {
        $rank = 1
        if ($Name -match 'RX\s*(\d)\d{3}\b') { $rank = 3; $line = "Radeon RX $($Matches[1])000 Series"; $hags = [int]$Matches[1] -in 7, 9 }
        elseif ($Name -match 'RX\s*\d{3}\b|RX Vega (?:56|64)\b|Radeon VII') { $rank = 3; $line = 'Radeon RX (รุ่นเก่า)' }
        else { $line = 'Radeon (ในตัว CPU)' }
    }
    elseif ($vendor -eq 'Intel') {
        $rank = 1; $line = 'Intel (ในตัว CPU)'
        if ($Name -match 'Arc.*[AB]\d{3}\b') { $rank = 3; $line = 'Intel Arc' }
    }
    [pscustomobject]@{ Vendor = $vendor; Name = $Name; Line = $line; Rank = $rank; Hags = $hags }
}

function Get-RefreshRate {
    if (-not ('FmbDisplay' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class FmbDisplay {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettingsW(string dev, int mode, ref DEVMODE dm);
    public static int[] Read() {
        DEVMODE c = new DEVMODE(); c.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettingsW(null, -1, ref c)) return new int[] { 0, 0, 0, 0 };
        int max = c.dmDisplayFrequency;
        DEVMODE d = new DEVMODE(); d.dmSize = c.dmSize;
        for (int i = 0; EnumDisplaySettingsW(null, i, ref d); i++)
            if (d.dmPelsWidth == c.dmPelsWidth && d.dmPelsHeight == c.dmPelsHeight && d.dmDisplayFrequency > max) max = d.dmDisplayFrequency;
        return new int[] { c.dmPelsWidth, c.dmPelsHeight, c.dmDisplayFrequency, max };
    }
}
'@
    }
    [FmbDisplay]::Read()
}

function Get-Hardware {
    $p = @(Get-CimInstance Win32_Processor)[0]
    $cpu = Resolve-Cpu $p.Name $p.Manufacturer $p.ProcessorId $p.SocketDesignation $p.NumberOfCores $p.L3CacheSize

    $gpus = @(Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -like 'PCI\*' } | ForEach-Object {
            $g = Resolve-Gpu $_.Name $_.PNPDeviceID
            $g | Add-Member DriverDate $_.DriverDate
            $g | Add-Member Driver $_.DriverVersion
            $g
        } | Sort-Object Rank -Descending)
    $gpu = if ($gpus.Count) { $gpus[0] } else { [pscustomobject]@{ Vendor = ''; Name = 'ไม่พบการ์ดจอ'; Line = ''; Rank = 0; Hags = $false; DriverDate = $null; Driver = '' } }

    $ram = @(Get-CimInstance Win32_PhysicalMemory)
    $v = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $build = [int]$v.CurrentBuild
    $hvci = $false
    try { $hvci = @((Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard).SecurityServicesRunning) -contains 2 } catch {}
    $disp = @(0, 0, 0, 0)
    try { $disp = Get-RefreshRate } catch {}
    $osName = if ($build -ge 22000) { 'Windows 11' } else { 'Windows 10' }

    [pscustomobject]@{
        Cpu = $cpu; Cores = $p.NumberOfCores; Threads = $p.NumberOfLogicalProcessors
        Gpu = $gpu; GpuCount = $gpus.Count
        RamGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
        RamSticks = $ram.Count; RamSpeed = ($ram | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
        Build = $build; Win11 = $build -ge 22000; OS = "$osName $($v.DisplayVersion)"; OSBuild = "$build.$($v.UBR)"
        Laptop = [bool](Get-CimInstance Win32_Battery)
        Hvci = $hvci; Width = $disp[0]; Height = $disp[1]; Hz = $disp[2]; MaxHz = $disp[3]
        FiveM = Test-Path (Join-Path $FIVEM_DIR 'FiveM.exe')
    }
}

# ---------------------------------------------------------------- registry, power and backup
function Open-Reg([string]$Path, [switch]$Create) {
    $hive, $sub = $Path -split '\\', 2
    $root = [Microsoft.Win32.RegistryKey]::OpenBaseKey($(if ($hive -eq 'HKLM') { 'LocalMachine' } else { 'CurrentUser' }), 'Registry64')
    if ($Create) { $root.CreateSubKey($sub) } else { $root.OpenSubKey($sub, $false) }
}
function Read-Reg([string]$Path, [string]$Name) {
    $k = Open-Reg $Path
    if (-not $k) { return [pscustomobject]@{ Exists = $false; Kind = ''; Value = $null } }
    try {
        if ($k.GetValueNames() -notcontains $Name) { return [pscustomobject]@{ Exists = $false; Kind = ''; Value = $null } }
        [pscustomobject]@{ Exists = $true; Kind = "$($k.GetValueKind($Name))"; Value = $k.GetValue($Name, $null, 'DoNotExpandEnvironmentNames') }
    } finally { $k.Close() }
}
function Write-Reg([string]$Path, [string]$Name, $Value, [string]$Kind) {
    $k = Open-Reg $Path -Create
    try {
        if ($Kind -eq 'Binary') { $Value = [byte[]]$Value }
        if ($Kind -eq 'MultiString') { $Value = [string[]]$Value }
        $k.SetValue($Name, $Value, [Microsoft.Win32.RegistryValueKind]$Kind)
    } finally { $k.Close() }
}
function Remove-Reg([string]$Path, [string]$Name) {
    if (-not (Read-Reg $Path $Name).Exists) { return }
    $k = Open-Reg $Path -Create
    try { $k.DeleteValue($Name, $false) } finally { $k.Close() }
}
function Get-Plan {
    if ((powercfg /getactivescheme | Out-String) -match '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}') { $Matches[0].ToLower() }
}
function Set-Plan([string]$Guid) {
    if ((powercfg /list | Out-String) -notmatch $Guid) { $null = powercfg /duplicatescheme $Guid $Guid }
    $null = powercfg /setactive $Guid
    if ((Get-Plan) -ne $Guid) { throw 'Windows ไม่ยอมเปลี่ยนแผนพลังงาน (เครื่องนี้อาจไม่มีแผนนี้)' }
}

function Read-Backup {
    if (Test-Path $BACKUP_FILE) { @((Get-Content $BACKUP_FILE -Raw -Encoding UTF8 | ConvertFrom-Json).Items | Where-Object { $_ }) } else { @() }
}
function Save-Backup($Items) {
    if (-not (Test-Path $DataDir)) { $null = New-Item -ItemType Directory $DataDir -Force }
    $tmp = "$BACKUP_FILE.tmp"
    @{ Items = @($Items) } | ConvertTo-Json -Depth 5 | Set-Content $tmp -Encoding UTF8
    Move-Item $tmp $BACKUP_FILE -Force
}
# Keeps the first (original) value only, so applying twice never overwrites it.
function Add-Backup([string]$Tweak, $Op) {
    $items = @(Read-Backup)
    $key = if ($Op.Type -eq 'power') { 'power' } else { "$($Op.Path)|$($Op.Name)" }
    if ($items | Where-Object { $_.Key -eq $key }) { return }
    if ($Op.Type -eq 'power') { $e = [pscustomobject]@{ Key = $key; Tweak = $Tweak; Type = 'power'; Path = ''; Name = ''; Exists = $true; Kind = ''; Value = (Get-Plan) } }
    else {
        $o = Read-Reg $Op.Path $Op.Name
        $e = [pscustomobject]@{ Key = $key; Tweak = $Tweak; Type = 'reg'; Path = $Op.Path; Name = $Op.Name; Exists = $o.Exists; Kind = $o.Kind; Value = $o.Value }
    }
    Save-Backup ($items + $e)
}

function Test-Op($Op) {
    if ($Op.Type -eq 'power') { return (Get-Plan) -eq $Op.Value }
    $c = Read-Reg $Op.Path $Op.Name
    $c.Exists -and "$($c.Value)" -eq "$($Op.Value)"
}
function Test-Tweak($T) {
    foreach ($o in $T.Ops) { if (-not (Test-Op $o)) { return $false } }
    $true
}
function Invoke-Tweak($T) {
    foreach ($o in $T.Ops) {
        if (Test-Op $o) { continue }
        Add-Backup $T.Id $o
        if ($o.Type -eq 'power') { Set-Plan $o.Value } else { Write-Reg $o.Path $o.Name $o.Value $o.Kind }
        if (-not (Test-Op $o)) { throw "เขียนค่า $($o.Name) ไม่สำเร็จ" }
    }
}
# Returns the number of values restored. Empty $Ids restores everything.
function Restore-Tweak([string[]]$Ids) {
    $n = 0
    foreach ($e in @(Read-Backup)) {
        if ($Ids -and $Ids -notcontains $e.Tweak) { continue }
        if ($e.Type -eq 'power') { Set-Plan $e.Value }
        elseif ($e.Exists) { Write-Reg $e.Path $e.Name $e.Value $e.Kind }
        else { Remove-Reg $e.Path $e.Name }
        $key = $e.Key
        Save-Backup @(Read-Backup | Where-Object { $_.Key -ne $key })
        $n++
    }
    $n
}

# ---------------------------------------------------------------- tweaks
function Merge-DxSetting([string]$Current, [string]$Name, [string]$Value) {
    $parts = @($Current -split ';' | Where-Object { $_ -and $_ -notlike "$Name=*" })
    if ($Current -match "(^|;)$Name=$Value(;|$)") { return $Current }
    (($parts + "$Name=$Value") -join ';') + ';'
}
function Reg($Path, $Name, $Value, $Kind = 'DWord') { [pscustomobject]@{ Type = 'reg'; Path = $Path; Name = $Name; Value = $Value; Kind = $Kind } }

function Get-GameExe {
    $sub = Join-Path $FIVEM_DIR 'FiveM.app\data\cache\subprocess'
    if (Test-Path $sub) { @(Get-ChildItem $sub -Filter 'FiveM*GTAProcess.exe' | Select-Object -ExpandProperty FullName) }
}
function Get-BestPlan($H) {
    if ($H.Cpu.DualX3D) { $PLAN_BALANCED } else { $PLAN_HIGH }
}

function Get-Tweaks($H) {
    $exes = @(Get-GameExe)
    $dx = 'HKCU\Software\Microsoft\DirectX\UserGpuPreferences'
    $out = New-Object Collections.ArrayList
    $add = {
        param($Id, $Title, $Desc, $Rec, $Ops, $Reboot = $false, $Warn = '')
        $null = $out.Add([pscustomobject]@{ Id = $Id; Title = $Title; Desc = $Desc; Rec = [bool]$Rec; Ops = @($Ops); Reboot = $Reboot; Warn = $Warn })
    }

    $active = Get-Plan
    $best = Get-BestPlan $H
    if ($H.Cpu.DualX3D) {
        & $add 'power' 'แผนพลังงาน: Balanced' 'CPU X3D แบบ 2 CCD ต้องใช้ Balanced เพื่อให้ Windows พักคอร์ฝั่งที่ไม่มี 3D V-Cache และส่งเกมไปรันคอร์ที่ถูกต้อง' ($active -ne $best) ([pscustomobject]@{ Type = 'power'; Value = $best })
    } else {
        $note = if ($H.Laptop) { 'โน้ตบุ๊ก: ร้อนและกินแบตมากขึ้น แนะนำใช้โหมดอัตโนมัติแทน' }
                elseif ($active -notin $PLAN_BALANCED, $PLAN_SAVER) { 'ตอนนี้ใช้แผนแบบกำหนดเองหรือแผนประสิทธิภาพสูงอยู่แล้ว จึงไม่จำเป็นต้องเปลี่ยน' }
                else { 'ให้ CPU คงความเร็วสูง ลดอาการเฟรมตกช่วงสั้น ๆ FiveM ใช้ CPU หนักเป็นหลัก' }
        & $add 'power' 'แผนพลังงาน: High performance' $note (-not $H.Laptop -and $active -in $PLAN_BALANCED, $PLAN_SAVER) ([pscustomobject]@{ Type = 'power'; Value = $best })
    }

    $gm = if ($H.Cpu.X3D) { 'จำเป็นกับ X3D: ช่วยให้ Windows จัดคอร์ให้เกมถูกต้อง' } elseif ($H.Cpu.Hybrid) { 'ช่วยให้เกมได้ความสำคัญก่อนงานเบื้องหลัง เหมาะกับ CPU ที่มี P-core และ E-core' } else { 'ให้ Windows ให้ความสำคัญกับเกมก่อนงานเบื้องหลัง' }
    & $add 'gamemode' 'เปิด Game Mode' $gm $true @((Reg 'HKCU\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1), (Reg 'HKCU\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1))

    & $add 'dvr' 'ปิดการอัดวิดีโอเบื้องหลังของ Xbox Game Bar' 'ลดภาระ GPU/CPU จากการอัดคลิปตลอดเวลา ตัว Game Bar ยังอยู่ แต่จะอัดคลิปผ่านมันไม่ได้' (-not $H.Cpu.DualX3D) @((Reg 'HKCU\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0), (Reg 'HKCU\System\GameConfigStore' 'GameDVR_Enabled' 0))

    if ($exes.Count) {
        $ifeo = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
        & $add 'priority' 'ให้ FiveM ได้คิว CPU ก่อนโปรแกรมอื่น' "ตั้ง Priority เป็น Above normal (พบตัวเกม $($exes.Count) เวอร์ชัน) ช่วยเมื่อเปิด Discord หรือเบราว์เซอร์ไปด้วย" $true @($exes | ForEach-Object { Reg "$ifeo\$(Split-Path $_ -Leaf)\PerfOptions" 'CpuPriorityClass' 6 })
    }
    if ($H.FiveM) {
        $targets = @(Join-Path $FIVEM_DIR 'FiveM.exe') + $exes
        & $add 'gpupref' 'ให้ FiveM ใช้การ์ดจอแรงเสมอ' $(if ($H.GpuCount -gt 1) { "เครื่องนี้มี GPU $($H.GpuCount) ตัว บังคับใช้ $($H.Gpu.Name)" } else { 'เครื่องนี้มี GPU ตัวเดียว ตั้งไปก็ไม่เพิ่ม FPS' }) ($H.GpuCount -gt 1) @($targets | ForEach-Object { Reg $dx $_ (Merge-DxSetting (Read-Reg $dx $_).Value 'GpuPreference' '2') 'String' })
    }
    if ($H.Build -ge 22621) {
        & $add 'windowed' 'ปรับปรุงเกมแบบหน้าต่าง/ไร้ขอบ' 'ลดความหน่วงของเกม DirectX 10/11 แบบ Borderless (ฟีเจอร์ของ Windows 11)' $true @(Reg $dx 'DirectXUserGlobalSettings' (Merge-DxSetting (Read-Reg $dx 'DirectXUserGlobalSettings').Value 'SwapEffectUpgradeEnable' '1') 'String')
    }
    if ($H.Build -ge 19041 -and $H.Gpu.Rank -ge 3) {
        $hd = if ($H.Gpu.Hags) { "$($H.Gpu.Line) รองรับเต็มที่ และจำเป็นสำหรับ Frame Generation" } else { "กับ $($H.Gpu.Line) ผลต่างน้อยและไม่แน่นอน ลองเปิดแล้ววัด FPS เองได้" }
        & $add 'hags' 'เปิด Hardware-accelerated GPU scheduling' $hd $H.Gpu.Hags @(Reg 'HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2) $true
    }
    & $add 'p2p' 'ปิดการแชร์ไฟล์อัปเดต Windows ให้เครื่องอื่น' 'กันการอัปโหลดเบื้องหลังที่ทำให้ปิงแกว่ง ตัว Windows Update ยังทำงานปกติ' $true @(Reg 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0)
    if (-not $H.Win11) {
        & $add 'bgapps' 'ปิดแอป Store ที่ทำงานเบื้องหลัง' 'คืน RAM และ CPU (เฉพาะ Windows 10) แอปบางตัวจะไม่แจ้งเตือนขณะปิดอยู่' $true @(Reg 'HKCU\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1)
    }
    & $add 'transparency' 'ปิดเอฟเฟกต์โปร่งใสของ Windows' 'ลดงาน GPU เล็กน้อย เห็นผลกับการ์ดจอรุ่นเล็กหรือการ์ดจอในตัว CPU' ($H.Gpu.Rank -lt 3) @(Reg 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0)
    & $add 'mouse' 'ปิดตัวเร่งเมาส์ (Mouse acceleration)' 'ไม่เพิ่ม FPS แต่เล็งได้สม่ำเสมอขึ้น มีผลหลังออกจากระบบแล้วเข้าใหม่' $false @((Reg 'HKCU\Control Panel\Mouse' 'MouseSpeed' '0' 'String'), (Reg 'HKCU\Control Panel\Mouse' 'MouseThreshold1' '0' 'String'), (Reg 'HKCU\Control Panel\Mouse' 'MouseThreshold2' '0' 'String'))
    if ($H.Hvci) {
        & $add 'hvci' 'ปิด Memory integrity (ลดความปลอดภัย)' 'อาจได้ FPS เพิ่มไม่กี่เปอร์เซ็นต์ แต่ลดการป้องกันมัลแวร์ระดับไดรเวอร์ และเกมบางเกมบังคับให้เปิด' $false @(Reg 'HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled' 0) $true 'การปิด Memory integrity ทำให้เครื่องเสี่ยงมัลแวร์ระดับไดรเวอร์มากขึ้น'
    }
    $out
}

function Get-Advice($H) {
    $a = New-Object Collections.ArrayList
    if ($H.MaxHz -gt $H.Hz + 1) { $null = $a.Add("จอรองรับ $($H.MaxHz) Hz แต่ตั้งไว้ $($H.Hz) Hz ปรับได้ที่ การตั้งค่า > จอภาพ > ขั้นสูง") }
    if ($H.RamSticks -eq 1) { $null = $a.Add('พบ RAM แถวเดียว ถ้าใส่เป็นคู่ (Dual channel) FiveM มักลื่นขึ้นชัดเจน') }
    if ($H.RamGB -lt 16) { $null = $a.Add("RAM $($H.RamGB) GB ค่อนข้างน้อยสำหรับเซิร์ฟเวอร์ที่มีม็อดเยอะ แนะนำ 16 GB") }
    if ($H.Gpu.DriverDate) {
        $m = [int](((Get-Date) - $H.Gpu.DriverDate).TotalDays / 30)
        if ($m -ge 6) { $null = $a.Add("ไดรเวอร์การ์ดจออายุประมาณ $m เดือน ควรเช็กตัวใหม่") }
    }
    if ($H.Cpu.Ultra -and $H.Build -eq 26100 -and [int]($H.OSBuild -split '\.')[1] -lt 2314) { $null = $a.Add('Core Ultra ควรใช้ Windows build 26100.2314 ขึ้นไป ให้อัปเดต Windows ก่อน') }
    if ($H.Cpu.X3D) { $null = $a.Add('CPU X3D ควรลง AMD Chipset Driver ล่าสุด และอย่าถอน Xbox Game Bar') }
    if (-not $H.Win11) { $null = $a.Add('Windows 10 หมดระยะสนับสนุนปกติแล้วตั้งแต่ ต.ค. 2025') }
    try {
        $d = Get-PSDrive ($FIVEM_DIR.Substring(0, 1))
        if ($d.Free -lt 20GB) { $null = $a.Add("ไดรฟ์ $($d.Name): เหลือ $([math]::Round($d.Free/1GB)) GB ควรเหลืออย่างน้อย 20 GB ให้แคช FiveM") }
    } catch {}
    if (-not $H.FiveM) { $null = $a.Add('ไม่พบ FiveM ในตำแหน่งปกติ รายการที่เกี่ยวกับ FiveM จะไม่แสดง') }
    $null = $a.Add('ในเกม: ลด Extended Distance Scaling, Population Density, Grass และ MSAA ก่อนอย่างอื่น')
    $a
}

function Test-GameRunning { [bool](Get-Process -Name 'FiveM*' -ErrorAction SilentlyContinue) }
function Get-CacheDirs {
    foreach ($n in 'server-cache', 'server-cache-priv') {
        $p = Join-Path $FIVEM_DIR "FiveM.app\data\$n"
        if (Test-Path $p) { $p }
    }
}

# ---------------------------------------------------------------- self test (changes nothing except a scratch key)
if ($SelfTest) {
    $h = Get-Hardware
    $h | Format-List | Out-String | Write-Output
    Get-Tweaks $h | ForEach-Object { '{0,-13} rec={1,-5} on={2,-5} ops={3}' -f $_.Id, $_.Rec, (Test-Tweak $_), $_.Ops.Count }
    Get-Advice $h | ForEach-Object { "- $_" }
    return
}

# ---------------------------------------------------------------- elevation
$me = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$me).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try { Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`"" } catch {}
    return
}

# ---------------------------------------------------------------- window
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="FiveM Boost" Width="1120" Height="780" MinWidth="960" MinHeight="640" WindowStartupLocation="CenterScreen"
        Background="#15181D" Foreground="#E8EAED" FontFamily="Leelawadee UI, Segoe UI" FontSize="14">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#E8EAED"/><Setter Property="Background" Value="#2A3038"/>
      <Setter Property="Padding" Value="14,9"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="5" Padding="{TemplateBinding Padding}" BorderThickness="1" BorderBrush="Transparent">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#E8EAED"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Grid Margin="20">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="84"/></Grid.RowDefinitions>
    <UniformGrid x:Name="Hw" Rows="1" Margin="-5,0,-5,14"/>
    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="310"/></Grid.ColumnDefinitions>
      <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="List" Margin="0,0,12,0"/></ScrollViewer>
      <Border Grid.Column="1" Background="#1D2127" CornerRadius="6" Padding="16">
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel>
          <TextBlock Text="คำแนะนำสำหรับเครื่องนี้" FontWeight="Bold" FontSize="15" Margin="0,0,0,8"/>
          <StackPanel x:Name="Advice"/>
          <Button x:Name="BtnDriver" Content="เปิดเว็บไดรเวอร์การ์ดจอ" Margin="0,12,0,0"/>
          <Button x:Name="BtnSearch" Content="ค้นเน็ตตามสเปกเครื่อง" Margin="0,8,0,0"/>
          <Button x:Name="BtnStartup" Content="จัดการแอปที่เปิดพร้อมเครื่อง" Margin="0,8,0,0"/>
          <Button x:Name="BtnCache" Content="ล้างแคชเซิร์ฟเวอร์ FiveM" Margin="0,8,0,0"/>
        </StackPanel></ScrollViewer>
      </Border>
    </Grid>
    <DockPanel Grid.Row="2" Margin="0,14,0,10" LastChildFill="False">
      <Button x:Name="BtnApply" Content="ปรับรายการที่เลือก" Background="#F0B232" Foreground="#15181D" FontWeight="Bold" Margin="0,0,8,0"/>
      <Button x:Name="BtnRec" Content="เลือกตามที่แนะนำ" Margin="0,0,8,0"/>
      <Button x:Name="BtnScan" Content="สแกนใหม่" Margin="0,0,8,0"/>
      <Button x:Name="BtnUndo" DockPanel.Dock="Right" Content="คืนค่าเดิมทั้งหมด"/>
      <CheckBox x:Name="Auto" VerticalAlignment="Center" Margin="10,0,0,0" Foreground="#E8EAED" VerticalContentAlignment="Center"
                Content="อัตโนมัติ: เร่งพลังงานตอนเปิด FiveM"
                ToolTip="เปลี่ยนแผนพลังงานเมื่อ FiveM เปิด และคืนแผนเดิมเมื่อปิดเกม ต้องเปิดโปรแกรมนี้ค้างไว้"/>
    </DockPanel>
    <TextBox x:Name="Log" Grid.Row="3" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Background="#101317" Foreground="#AEB5BF" BorderThickness="0" Padding="10,8" FontSize="13"/>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'Hw', 'List', 'Advice', 'BtnDriver', 'BtnSearch', 'BtnStartup', 'BtnCache', 'BtnApply', 'BtnRec', 'BtnScan', 'BtnUndo', 'Auto', 'Log') { $ui[$n] = $win.FindName($n) }
$state = @{ Hw = $null; Tweaks = @(); Rows = @{}; AutoPlan = $null }

function Write-Log([string]$Text) {
    $line = "$(Get-Date -Format 'HH:mm:ss')  $Text"
    $ui.Log.AppendText("$line`r`n"); $ui.Log.ScrollToEnd()
    if ($Shot) { return }
    try {
        if (-not (Test-Path $DataDir)) { $null = New-Item -ItemType Directory $DataDir -Force }
        Add-Content $LOG_FILE "$(Get-Date -Format 'yyyy-MM-dd') $line" -Encoding UTF8
    } catch {}
}
function New-Text([string]$Text, [string]$Color = '#E8EAED', [double]$Size = 14, [switch]$Bold) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text; $t.Foreground = $Color; $t.FontSize = $Size; $t.TextWrapping = 'Wrap'
    if ($Bold) { $t.FontWeight = 'Bold' }
    $t
}
function New-Card($Child, [string]$Margin, [string]$Padding = '14,11') {
    $b = New-Object Windows.Controls.Border
    $b.Background = '#1D2127'; $b.CornerRadius = '6'; $b.Padding = $Padding; $b.Margin = $Margin; $b.Child = $Child
    $b
}
function Confirm-Box([string]$Text) {
    [Windows.MessageBox]::Show($win, $Text, 'FiveM Boost', 'YesNo', 'Question') -eq 'Yes'
}

function Update-Status {
    $state.Tweaks = @(Get-Tweaks $state.Hw)
    foreach ($t in $state.Tweaks) {
        $row = $state.Rows[$t.Id]
        if (-not $row) { continue }
        $on = Test-Tweak $t
        $row.On = $on
        $row.Box.IsEnabled = -not $on
        if ($on) { $row.Box.IsChecked = $false; $row.Badge.Text = 'ตั้งไว้แล้ว'; $row.Badge.Foreground = '#6CCB8B' }
        elseif ($t.Rec) { $row.Badge.Text = 'แนะนำ'; $row.Badge.Foreground = '#F0B232' }
        else { $row.Badge.Text = 'ทางเลือก'; $row.Badge.Foreground = '#8F98A3' }
    }
}
function Select-Recommended {
    foreach ($t in $state.Tweaks) { $r = $state.Rows[$t.Id]; $r.Box.IsChecked = $t.Rec -and -not $r.On }
}
function Invoke-Scan {
    $state.Hw = $h = Get-Hardware
    $ui.Hw.Children.Clear()
    $cards = @(
        @('CPU', $h.Cpu.Name, "$($h.Cpu.Line)$(if ($h.Cpu.Socket) { "  |  $($h.Cpu.Socket)" })  |  $($h.Cores) คอร์ $($h.Threads) เธรด"),
        @('การ์ดจอ', $h.Gpu.Name, "$($h.Gpu.Line)  |  ไดรเวอร์ $($h.Gpu.Driver)"),
        @('RAM และจอ', "$($h.RamGB) GB  $($h.RamSpeed) MT/s", "$($h.RamSticks) แถว  |  จอ $($h.Width)x$($h.Height) @ $($h.Hz) Hz"),
        @('ระบบ', $h.OS, "Build $($h.OSBuild)  |  FiveM: $(if ($h.FiveM) { 'พบแล้ว' } else { 'ไม่พบ' })"))
    foreach ($c in $cards) {
        $s = New-Object Windows.Controls.StackPanel
        $null = $s.Children.Add((New-Text $c[0] '#8F98A3' 12))
        $null = $s.Children.Add((New-Text $c[1] '#FFFFFF' 16 -Bold))
        $null = $s.Children.Add((New-Text $c[2] '#AEB5BF' 12))
        $null = $ui.Hw.Children.Add((New-Card $s '5,0'))
    }
    $ui.List.Children.Clear(); $state.Rows = @{}
    foreach ($t in (Get-Tweaks $h)) {
        $g = New-Object Windows.Controls.DockPanel
        $badge = New-Text '' '#8F98A3' 12 -Bold
        $badge.Margin = '12,2,0,0'; [Windows.Controls.DockPanel]::SetDock($badge, 'Right')
        $s = New-Object Windows.Controls.StackPanel
        $null = $s.Children.Add((New-Text ($t.Title + $(if ($t.Reboot) { '  (ต้องรีสตาร์ต)' })) '#FFFFFF' 14 -Bold))
        $null = $s.Children.Add((New-Text $t.Desc '#AEB5BF' 13))
        $box = New-Object Windows.Controls.CheckBox
        $box.Content = $s; $box.Padding = '8,0,0,0'
        $null = $g.Children.Add($badge); $null = $g.Children.Add($box)
        $null = $ui.List.Children.Add((New-Card $g '0,0,0,8'))
        $state.Rows[$t.Id] = @{ Box = $box; Badge = $badge; On = $false }
    }
    $ui.Advice.Children.Clear()
    foreach ($x in (Get-Advice $h)) { $b = New-Text $x '#C9CED6' 13; $b.Margin = '0,0,0,9'; $null = $ui.Advice.Children.Add($b) }
    Update-Status; Select-Recommended
    Write-Log "สแกนเสร็จ: $($h.Cpu.Name) + $($h.Gpu.Name)"
}
# Runs a button action so that an error lands in the log instead of closing the window.
function Invoke-Safe([scriptblock]$Action) {
    $win.Cursor = 'Wait'
    try { & $Action } catch { Write-Log "ผิดพลาด: $($_.Exception.Message)" } finally { $win.Cursor = $null }
}

$ui.BtnScan.Add_Click({ Invoke-Safe { Invoke-Scan } })
$ui.BtnRec.Add_Click({ Select-Recommended })
$ui.BtnApply.Add_Click({ Invoke-Safe {
            $sel = @($state.Tweaks | Where-Object { $state.Rows[$_.Id].Box.IsChecked })
            if (-not $sel.Count) { Write-Log 'ยังไม่ได้เลือกรายการ'; return }
            if (($sel.Id -contains 'power') -and $state.AutoPlan) { Write-Log 'ปิดโหมดอัตโนมัติก่อนเปลี่ยนแผนพลังงานถาวร'; return }
            $msg = "จะปรับ $($sel.Count) รายการ ค่าเดิมจะถูกสำรองไว้และกดคืนได้"
            foreach ($w in $sel | Where-Object Warn) { $msg += "`n`nคำเตือน: $($w.Warn)" }
            if (-not (Confirm-Box "$msg`n`nดำเนินการเลยไหม")) { return }
            $reboot = $false
            foreach ($t in $sel) {
                try { Invoke-Tweak $t; Write-Log "สำเร็จ: $($t.Title)"; if ($t.Reboot) { $reboot = $true } }
                catch { Write-Log "ไม่สำเร็จ: $($t.Title) - $($_.Exception.Message)" }
            }
            Update-Status
            Write-Log $(if ($reboot) { 'เสร็จแล้ว รีสตาร์ตเครื่องเพื่อให้มีผลครบ' } else { 'เสร็จแล้ว ปิดแล้วเปิด FiveM ใหม่เพื่อให้มีผล' })
        } })
$ui.BtnUndo.Add_Click({ Invoke-Safe {
            $ui.Auto.IsChecked = $false
            $items = @(Read-Backup)
            if (-not $items.Count) { Write-Log 'ไม่มีค่าที่ต้องคืน'; return }
            if (-not (Confirm-Box "คืนค่าเดิมทั้งหมด $($items.Count) ค่าไหม")) { return }
            $n = Restore-Tweak @()
            Update-Status; Write-Log "คืนค่าเดิมแล้ว $n ค่า (บางรายการต้องรีสตาร์ต)"
        } })
$ui.BtnDriver.Add_Click({
        $u = switch ($state.Hw.Gpu.Vendor) { 'NVIDIA' { 'https://www.nvidia.com/Download/index.aspx' } 'AMD' { 'https://www.amd.com/en/support/download/drivers.html' } default { 'https://www.intel.com/content/www/us/en/download-center/home.html' } }
        Start-Process $u
    })
$ui.BtnSearch.Add_Click({
        $h = $state.Hw
        Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString("FiveM best settings FPS $($h.Cpu.Name) $($h.Gpu.Name) $($h.OS)"))
    })
$ui.BtnStartup.Add_Click({ Start-Process 'ms-settings:startupapps' })
$ui.BtnCache.Add_Click({ Invoke-Safe {
            if (Test-GameRunning) { Write-Log 'ปิด FiveM ก่อนล้างแคช'; return }
            $dirs = @(Get-CacheDirs)
            if (-not $dirs.Count) { Write-Log 'ไม่พบแคช FiveM'; return }
            $size = ($dirs | ForEach-Object { Get-ChildItem -LiteralPath $_ -Recurse -File -Force -ErrorAction SilentlyContinue } | Measure-Object Length -Sum).Sum
            $gb = [math]::Round($size / 1GB, 1)
            if (-not (Confirm-Box "ลบแคชเซิร์ฟเวอร์ $gb GB ไหม`n`nกู้คืนไม่ได้ และต้องโหลดไฟล์เซิร์ฟเวอร์ใหม่ตอนเข้าครั้งแรก ควรทำเมื่อเกมค้างหรือกระตุกผิดปกติเท่านั้น")) { return }
            $bad = 0
            foreach ($f in Get-ChildItem -LiteralPath $dirs -Force) { try { Remove-Item -LiteralPath $f.FullName -Recurse -Force } catch { $bad++ } }
            Write-Log $(if ($bad) { "ล้างแคชแล้ว แต่ลบไม่ได้ $bad รายการ" } else { "ล้างแคชแล้ว $gb GB" })
        } })

# Automatic mode: the previous plan is written to disk so it survives a crash of this program.
$autoFile = Join-Path $DataDir 'autoplan.txt'
function Stop-AutoPlan {
    if (-not $state.AutoPlan) { return }
    Set-Plan $state.AutoPlan
    $state.AutoPlan = $null
    Remove-Item $autoFile -ErrorAction SilentlyContinue
    Write-Log 'อัตโนมัติ: คืนแผนพลังงานเดิมแล้ว'
    Update-Status
}
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(5)
$timer.Add_Tick({
        try {
            $run = [bool](Get-Process -Name 'FiveM*GTAProcess' -ErrorAction SilentlyContinue)
            if ($run -and -not $state.AutoPlan) {
                $cur = Get-Plan; $best = Get-BestPlan $state.Hw
                if ($cur -ne $best -and ($state.Hw.Cpu.DualX3D -or $cur -in $PLAN_BALANCED, $PLAN_SAVER)) {
                    if (-not (Test-Path $DataDir)) { $null = New-Item -ItemType Directory $DataDir -Force }
                    Set-Content $autoFile $cur -Encoding ASCII
                    Set-Plan $best
                    $state.AutoPlan = $cur
                    Write-Log 'อัตโนมัติ: พบ FiveM เปลี่ยนแผนพลังงานแล้ว'
                    Update-Status
                }
            }
            elseif (-not $run) { Stop-AutoPlan }
        } catch { $timer.Stop(); $ui.Auto.IsChecked = $false; Write-Log "โหมดอัตโนมัติหยุด: $($_.Exception.Message)" }
    })
$ui.Auto.Add_Checked({ $timer.Start(); Write-Log 'เปิดโหมดอัตโนมัติ ย่อหน้าต่างนี้ไว้ได้ แต่อย่าปิด' })
$ui.Auto.Add_Unchecked({ $timer.Stop(); Invoke-Safe { Stop-AutoPlan } })
$win.Add_Closing({ $timer.Stop(); try { Stop-AutoPlan } catch {} })

Invoke-Safe { Invoke-Scan }
if (-not $Shot -and (Test-Path $autoFile)) {
    $state.AutoPlan = (Get-Content $autoFile -Raw).Trim()
    if (Test-GameRunning) { $ui.Auto.IsChecked = $true } else { Invoke-Safe { Stop-AutoPlan } }
}
# Settings live per user: warn when elevation switched to another account.
try {
    $owner = (Get-Process explorer -IncludeUserName | Select-Object -First 1).UserName
    if ($owner -and $owner -ne $me.Name) { Write-Log "คำเตือน: โปรแกรมรันด้วยบัญชี $($me.Name) แต่คุณใช้งานบัญชี $owner ค่าบางอย่างจะไม่ไปถึงบัญชีที่ใช้เล่นเกม" }
} catch {}

if ($Shot) {
    $win.Add_ContentRendered({
            $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$win.ActualWidth), ([int]$win.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
            $bmp.Render($win)
            $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
            $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
            $fs = [IO.File]::Create($Shot); $enc.Save($fs); $fs.Close()
            $win.Close()
        })
}
$null = $win.ShowDialog()
