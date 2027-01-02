# make-usb.ps1 - 制作 Tesla 2026.26.200.11 车机离线配置工具盘（Windows，个人自用车辆）
# 双击 make-usb.bat 运行（会自动请求管理员权限）

param([int]$DeviceId = -1)
$ErrorActionPreference = 'Stop'
try { & chcp.com 65001 | Out-Null } catch {}
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$Root       = Split-Path -Parent $MyInvocation.MyCommand.Path
$PayloadDir = Join-Path $Root 'payload\tesla-eap'
$N2File     = Join-Path $Root 'n2_payload.bin'
$BackupDir  = Join-Path $Root 'backups'

function Pause-Exit([int]$code = 0) {
    Write-Host ''
    [void](Read-Host '按回车键退出')
    exit $code
}

function Fail([string]$msg) {
    Write-Host ''
    Write-Host ('[X] ' + $msg) -ForegroundColor Red
    Pause-Exit 1
}

try {
    # 0) 管理员权限检查
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host '需要管理员权限来写 U 盘，正在请求（请点“是”）...'
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"')) | Out-Null
        exit 0
    }

    foreach ($f in @($PayloadDir, $N2File)) {
        if (-not (Test-Path -LiteralPath $f)) { Fail ('缺少文件：' + $f + '（请确认 zip 已完整解压）') }
    }
    $payloadBytes = [System.IO.File]::ReadAllBytes($N2File)
    if ($payloadBytes.Length -ne 512) { Fail 'n2_payload.bin 必须为 512 字节' }

    # 1) 列出 USB 外置盘
    $disks = @(Get-Disk | Where-Object { $_.BusType -eq 'USB' -and -not $_.IsSystem -and -not $_.IsBoot } | Sort-Object Number)
    if ($disks.Count -eq 0) { Fail '没有检测到 USB 外置 U 盘，请插好 U 盘后重试' }
    Write-Host ''
    Write-Host '检测到 USB 外置 U 盘：' -ForegroundColor Cyan
    foreach ($d in $disks) {
        $gb = [math]::Round($d.Size / 1GB, 1)
        Write-Host ('  [' + $d.Number + ']  ' + $d.FriendlyName + '  ' + $gb + ' GB')
    }
    Write-Host ''
    if ($DeviceId -lt 0) {
        if ($disks.Count -eq 1) {
            $DeviceId = [int]$disks[0].Number
            Write-Host ('使用唯一的 U 盘：磁盘 ' + $DeviceId)
        } else {
            $sel = Read-Host '输入要制作的磁盘编号（上面方括号里的数字）'
            if (-not ($sel -match '^\d+$')) { Fail '输入的不是数字' }
            $DeviceId = [int]$sel
        }
    }
    $disk = Get-Disk -Number $DeviceId -ErrorAction SilentlyContinue
    if (-not $disk -or $disk.BusType -ne 'USB' -or $disk.IsSystem -or $disk.IsBoot) { Fail ('磁盘 ' + $DeviceId + ' 不是可用的 USB 外置盘') }
    $totalBytes = [int64]$disk.Size
    $sectorSize = [int]$disk.LogicalSectorSize
    if ($sectorSize -ne 512) { Fail ('该 U 盘逻辑扇区 ' + $sectorSize + ' 字节，需要 512，请换一支 U 盘') }
    if ($totalBytes -lt 320MB -or $totalBytes -gt 600GB) { Fail '该盘容量不在允许范围（320MB ~ 600GB），已拒绝' }
    $totalMb = [int64][math]::Floor($totalBytes / 1MB)
    $partMb  = [int64][math]::Min([int64]($totalMb - 64), [int64]32000)
    if ($partMb -lt 256) { Fail 'U 盘容量太小（至少约 320MB）' }
    if (($totalMb - $partMb) -lt 64) { Fail 'U 盘容量太小，尾部无法保留未分配区' }

    Write-Host ''
    Write-Host '即将制作 Tesla 车机配置工具盘（2026.26.200.11）：' -ForegroundColor Yellow
    Write-Host ('  磁盘    : 磁盘 ' + $DeviceId + '（' + $disk.FriendlyName + '，' + [math]::Round($totalBytes / 1GB, 1) + ' GB）')
    Write-Host ('  分区    : MBR + FAT32 卷标 TESLA，' + $partMb + ' MB（尾部保留 ' + ($totalMb - $partMb) + ' MB 未分配）')
    Write-Host ('  标签扇区: LBA ' + ([int64][math]::Floor($totalBytes / 512) - 2) + '（整盘倒数第二个 512B 扇区）')
    Write-Host ''
    Write-Host '[!] 会清空该 U 盘上的全部数据，且无法恢复。' -ForegroundColor Red
    $ans = Read-Host '确认请输入 YES'
    if ($ans -ne 'YES') { Fail '已取消' }

    # 2) diskpart 格式化：MBR + FAT32，尾部留未分配区
    Write-Host '-> 正在格式化（diskpart，约 10~60 秒）...'
    $dp = Join-Path $env:TEMP ('tesla_dp_' + [guid]::NewGuid().ToString('N') + '.txt')
    $dpLines = @(
        ('select disk ' + $DeviceId),
        'clean',
        'convert mbr',
        ('create partition primary size=' + $partMb),
        'format fs=fat32 quick label=TESLA',
        'assign',
        'exit'
    )
    [System.IO.File]::WriteAllText($dp, (($dpLines -join "`r`n") + "`r`n"), [System.Text.Encoding]::ASCII)
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $dpOut = (& diskpart /s $dp 2>&1 | Out-String)
    $dpCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    Remove-Item -LiteralPath $dp -Force -ErrorAction SilentlyContinue
    if ($dpCode -ne 0) { Write-Host $dpOut; Fail ('diskpart 格式化失败（退出码 ' + $dpCode + '）') }

    # 3) 等盘符
    $letter = ''; $partNo = 1
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 1
        $p = @(Get-Partition -DiskNumber $DeviceId -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter } | Sort-Object PartitionNumber)
        if ($p.Count -gt 0) { $letter = [string]$p[0].DriveLetter; $partNo = [int]$p[0].PartitionNumber; break }
    }
    if (-not $letter) { Fail '格式化后没等到盘符，请重新插拔 U 盘后再试' }
    $mount = $letter + ':\'
    Write-Host ('  已挂载：' + $mount)

    # 4) 复制脚本并校验
    Write-Host '-> 正在复制脚本到 U 盘并校验...'
    $dst = Join-Path $mount 'tesla-eap'
    if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
    New-Item -ItemType Directory -Path $dst -Force | Out-Null
    $srcRootLen = (Resolve-Path -LiteralPath $PayloadDir).Path.Length + 1
    Get-ChildItem -LiteralPath $PayloadDir -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($srcRootLen)
        $target = Join-Path $dst $rel
        $tdir = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $tdir)) { New-Item -ItemType Directory -Path $tdir -Force | Out-Null }
        Copy-Item -LiteralPath $_.FullName -Destination $target -Force
        $h1 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
        $h2 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
        if ($h1 -ne $h2) { Fail ('复制校验失败：' + $rel) }
        Write-Host ('  ' + $rel + '  OK')
    }

    # 5) 移除盘符 -> 写标签扇区 -> 回读校验
    Write-Host '-> 正在写入标签扇区并回读校验...'
    try { Remove-PartitionAccessPath -DiskNumber $DeviceId -PartitionNumber $partNo -AccessPath $mount -ErrorAction SilentlyContinue } catch {}
    Start-Sleep -Seconds 2
    $rawPath = '\\.\PhysicalDrive' + $DeviceId
    $totalSectors = [int64][math]::Floor($totalBytes / 512)
    $sector = $totalSectors - 2
    $offset = [int64]($sector * 512)
    if (-not (Test-Path -LiteralPath $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }
    $ok = $false; $lastErr = ''
    for ($attempt = 1; $attempt -le 3 -and -not $ok; $attempt++) {
        $fs = $null
        try {
            $fs = [System.IO.FileStream]::new($rawPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None, 512)
            $orig = New-Object byte[] 512
            [void]$fs.Seek($offset, [System.IO.SeekOrigin]::Begin)
            $read = 0
            while ($read -lt 512) { $n = $fs.Read($orig, $read, 512 - $read); if ($n -le 0) { break }; $read += $n }
            if ($read -ne 512) { throw '读取原扇区失败' }
            $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
            [System.IO.File]::WriteAllBytes((Join-Path $BackupDir ('n2-orig_disk' + $DeviceId + '_' + $stamp + '.bin')), $orig)

            [void]$fs.Seek($offset, [System.IO.SeekOrigin]::Begin)
            $fs.Write($payloadBytes, 0, 512)
            $fs.Flush($true)

            $check = New-Object byte[] 512
            [void]$fs.Seek($offset, [System.IO.SeekOrigin]::Begin)
            $read = 0
            while ($read -lt 512) { $n = $fs.Read($check, $read, 512 - $read); if ($n -le 0) { break }; $read += $n }
            if ($read -ne 512) { throw '回读失败' }
            for ($j = 0; $j -lt 512; $j++) { if ($check[$j] -ne $payloadBytes[$j]) { throw ('回读不一致（偏移 ' + $j + '）') } }
            $fs.Close(); $fs = $null
            $ok = $true
        } catch {
            $lastErr = $_.Exception.Message
            if ($fs) { try { $fs.Close() } catch {}; $fs = $null }
            if ($attempt -lt 3) { Start-Sleep -Milliseconds 1500 }
        }
    }
    if (-not $ok) {
        try { Add-PartitionAccessPath -DiskNumber $DeviceId -PartitionNumber $partNo -AssignDriveLetter -ErrorAction SilentlyContinue } catch {}
        Fail ('写入标签扇区失败（扇区 ' + $sector + '）：' + $lastErr + '；请关闭资源管理器/杀毒软件的 U 盘扫描，重新插拔 U 盘后再试')
    }

    # 6) 重新挂载
    try {
        Add-PartitionAccessPath -DiskNumber $DeviceId -PartitionNumber $partNo -AssignDriveLetter -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
    } catch {}

    Write-Host ''
    Write-Host ('[OK] 制作完成（512 字节标签扇区已写入并回读一致，LBA ' + $sector + '）') -ForegroundColor Green
    Write-Host ('  校验 sha256：' + (Get-FileHash -LiteralPath $N2File -Algorithm SHA256).Hash.Substring(0, 16).ToLower() + '...')
    Write-Host ''
    Write-Host '下一步：'
    Write-Host '  1) 在资源管理器里「弹出」U 盘后拔下'
    Write-Host '  2) 车机 P 档、屏幕亮着：插上 U 盘等 5 秒 -> 拔出 -> 马上插回保持'
    Write-Host '  3) 等 3~6 分钟（黑屏/重启属正常），EAP 出现即完成'
    Write-Host '  4) 首次安装 PlaidBox 需车机有网（连手机热点/Wi-Fi）'
    Pause-Exit 0
} catch {
    Fail $_.Exception.Message
}
