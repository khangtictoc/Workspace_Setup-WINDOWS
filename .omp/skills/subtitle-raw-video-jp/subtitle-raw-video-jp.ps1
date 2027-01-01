#requires -Version 5.1
<#
.SYNOPSIS
  Raw Japanese video -> subtitles (default output: English).

.DESCRIPTION
  Check hardware and missing components, set up the local pipeline
  (Subtitle Edit + seconv + faster-whisper large-v3 word-level ASR +
  llama.cpp/Qwen2.5 translation), and run it on a video file.

  Actions:
    Check (default)  Dry run: hardware, installed/missing components, model plan.
    Setup            Install missing components (-DryRun previews without changes).
    Run              Transcribe (word-level cues) -> translate -> polish a video.
    Benchmark        Start llama-server with a GGUF and run `llmfit bench` on it.

.PARAMETER InputPath
  Video (or audio) file for -Action Run. For -Action Benchmark: path to a .gguf
  model (default: the planned Qwen model in the tool home).

.PARAMETER Target
  Output subtitle language code (default: en). Use ja for transcript only.

.PARAMETER ModelProfile
  balanced (default, fits the detected GPU) or quality (larger LLM, more resources/time).

.PARAMETER ToolHome
  Where tools/models live. Default: D:\AI\whisper.

.PARAMETER DryRun
  For -Action Setup: print the plan and exit without changing anything.

.PARAMETER OpenInSubtitleEdit
  For -Action Run: open the final subtitle in Subtitle Edit.

.PARAMETER UseLlmfit
  Optional: install/report/run the llmfit benchmark (real tok/s measurement) in
  addition to the knowledge-based model plan. Default stays knowledge-based.

.PARAMETER Port
  Local port for the llama-server translation helper (default: 8099).

.PARAMETER Synopsis
  Short content summary for the context-aware translation engine.
#>
[CmdletBinding()]
param(
    [ValidateSet("Check", "Setup", "Run", "Benchmark")]
    [string]$Action = "Check",

    [string]$InputPath,

    [string]$Target = "en",

    [Alias("Profile")]
    [ValidateSet("balanced", "quality")]
    [string]$ModelProfile = "balanced",

    [string]$ToolHome = "D:\AI\whisper",

    [switch]$DryRun,

    [switch]$OpenInSubtitleEdit,

    [switch]$UseLlmfit,

    [int]$Port = 8099,

    [string]$Synopsis = "Japanese adult video dialogue: casual, intimate spoken Japanese with adult scenes."
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$script:StackVersion = "1.1.0"

$script:Pins = @{
    SeconvVersion = "v5.5.0"
    SeconvAsset   = "SeConv-Windows-x64.zip"
    LlamaCppBuild = "b13880"
    LlmfitVersion = "v1.1.28"
    WhisperModel  = "Systran/faster-whisper-large-v3"
}
$script:ApproxModelGb = @{ "3B" = 1.9; "7B" = 4.7; "14B" = 9.0; "32B" = 19.8 }
$script:ApproxWhisperGb = 3.0
$script:ApproxRuntimeGb = 1.5
$script:ApproxLlamaGb = 0.7


function Resolve-Target {
    param([string]$Value)
    if ($Value -notmatch '^[a-z]{2,3}$') {
        throw "Invalid -Target '$Value': use a 2-3 letter language code (en, vi, ja, ...)."
    }
    return $Value.ToLowerInvariant()
}

function Find-SubtitleEditExe {
    $candidates = @(
        (Join-Path $env:ProgramFiles "Subtitle Edit\SubtitleEdit.exe"),
        (Join-Path ${env:ProgramFiles(x86)} "Subtitle Edit\SubtitleEdit.exe")
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    $cmd = Get-Command SubtitleEdit.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-Hardware {
    param([string]$ToolHome)
    $gpuName = $null
    $vramMb = 0
    $cudaVersion = 0.0
    if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
        $csv = & nvidia-smi --query-gpu=name,memory.total --format=csv,noheader,nounits 2>$null
        if ($LASTEXITCODE -eq 0 -and $csv) {
            $first = ($csv | Select-Object -First 1).ToString()
            $parts = $first -split ","
            if ($parts.Count -ge 2) {
                $gpuName = $parts[0].Trim()
                $vramMb = [int]$parts[1].Trim()
            }
        }
        $header = & nvidia-smi 2>$null | Select-String -Pattern "CUDA (?:UMD )?Version:\s*([\d.]+)" | Select-Object -First 1
        if ($header -and $header.Matches.Count -gt 0) {
            $cudaVersion = [double]$header.Matches[0].Groups[1].Value
        }
    }
    $ramGb = 0.0
    try {
        $ramGb = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
    } catch { }
    $cpu = ""
    try {
        $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
    } catch { }
    $freeGb = 0.0
    $driveLetter = ""
    if ($ToolHome -match '^([A-Za-z]):') { $driveLetter = $Matches[1].ToUpperInvariant() }
    if ($driveLetter) {
        try {
            $freeGb = [math]::Round((Get-PSDrive -Name $driveLetter).Free / 1GB, 1)
        } catch { }
    }
    return [pscustomobject]@{
        GpuName     = $gpuName
        VramMb      = $vramMb
        CudaVersion = $cudaVersion
        RamGb       = $ramGb
        Cpu         = $cpu
        FreeGb      = $freeGb
        DriveLetter = $driveLetter
    }
}

function Get-TranslatorSize {
    param([int]$VramMb, [string]$ModelProfile)
    if ($ModelProfile -eq "quality") {
        if ($VramMb -ge 12000) { return "32B" }
        if ($VramMb -ge 6000) { return "14B" }
        return "7B"
    }
    if ($VramMb -ge 12000) { return "14B" }
    if ($VramMb -ge 6000) { return "7B" }
    return "3B"
}

function Get-PathsPlan {
    param([string]$ToolHome, [string]$ModelProfile, [int]$VramMb)
    $size = Get-TranslatorSize -VramMb $VramMb -ModelProfile $ModelProfile
    $qwenFile = "Qwen2.5-${size}-Instruct-Q4_K_M.gguf"
    return [pscustomobject]@{
        ToolHome     = $ToolHome
        VenvPython   = Join-Path $ToolHome "venv\Scripts\python.exe"
        TranscribePy = Join-Path $ToolHome "transcribe.py"
        LargeV3Dir   = Join-Path $ToolHome "models\faster-whisper-large-v3"
        Seconv       = Join-Path $ToolHome "seconv\seconv.exe"
        LlamaServer  = Join-Path $ToolHome "seconv\llama.cpp\llama-server.exe"
        LlmfitExe    = Join-Path $ToolHome "llmfit\llmfit.exe"
        QwenSize     = $size
        QwenFile     = $qwenFile
        QwenPath     = Join-Path $ToolHome ("models\" + $qwenFile)
    }
}

function Find-LlmfitExe {
    param([string]$LlmfitDir)
    if ($LlmfitDir -and (Test-Path $LlmfitDir)) {
        $exe = Get-ChildItem -Path $LlmfitDir -Filter "llmfit.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($exe) { return $exe.FullName }
    }
    $cmd = Get-Command llmfit.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Test-PythonDeps {
    param([string]$VenvPython)
    if (-not (Test-Path $VenvPython)) { return $false }
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $null = & $VenvPython -c "import faster_whisper, ctranslate2" 2>&1
    $ok = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $previous
    return $ok
}

function Get-ComponentStatus {
    param($Paths, [string]$Target, [switch]$UseLlmfit)
    $seExe = Find-SubtitleEditExe
    $depsOk = Test-PythonDeps -VenvPython $Paths.VenvPython
    $items = @()

    $items += [pscustomobject][ordered]@{
        Name   = "Subtitle Edit (GUI)"
        Ok     = [bool]$seExe
        Detail = $(if ($seExe) { $seExe } else { "winget install --id Nikse.SubtitleEdit -e" })
    }
    $items += [pscustomobject][ordered]@{
        Name   = "seconv (Subtitle Edit CLI, $($script:Pins.SeconvVersion))"
        Ok     = (Test-Path $Paths.Seconv)
        Detail = $Paths.Seconv
    }
    $items += [pscustomobject][ordered]@{
        Name   = "Python venv + faster-whisper + CUDA libs"
        Ok     = $depsOk
        Detail = $Paths.VenvPython
    }
    $items += [pscustomobject][ordered]@{
        Name   = "transcribe.py"
        Ok     = (Test-Path $Paths.TranscribePy)
        Detail = $Paths.TranscribePy
    }
    $items += [pscustomobject][ordered]@{
        Name   = "faster-whisper-large-v3 model (~3 GB)"
        Ok     = (Test-Path (Join-Path $Paths.LargeV3Dir "model.bin"))
        Detail = $Paths.LargeV3Dir
    }
    if ($Target -ne "ja") {
        $items += [pscustomobject][ordered]@{
            Name   = "llama.cpp llama-server ($($script:Pins.LlamaCppBuild))"
            Ok     = (Test-Path $Paths.LlamaServer)
            Detail = $Paths.LlamaServer
        }
        $items += [pscustomobject][ordered]@{
            Name   = "Qwen2.5-$($Paths.QwenSize)-Instruct Q4_K_M (~$($script:ApproxModelGb[$Paths.QwenSize]) GB)"
            Ok     = (Test-Path $Paths.QwenPath)
            Detail = $Paths.QwenPath
        }
    }
    if ($UseLlmfit) {
        $llmfitExe = Find-LlmfitExe -LlmfitDir (Split-Path $Paths.LlmfitExe -Parent)
        $items += [pscustomobject][ordered]@{
            Name   = "llmfit benchmark (optional, $($script:Pins.LlmfitVersion))"
            Ok     = [bool]$llmfitExe
            Detail = $(if ($llmfitExe) { $llmfitExe } else { "expected at $($Paths.LlmfitExe) or winget AlexsJones.llmfit" })
        }
    }
    return $items
}

function Get-PlannedDownloadGb {
    param($Paths, $Status, [string]$Target, $Hw)
    $total = 0.0
    foreach ($item in $Status) {
        if ($item.Ok) { continue }
        if ($item.Name -like "faster-whisper-large-v3*") { $total += $script:ApproxWhisperGb }
        elseif ($item.Name -like "Python venv*") { $total += $script:ApproxRuntimeGb }
        elseif ($item.Name -like "seconv*") { $total += 0.05 }
        elseif ($item.Name -like "llama.cpp*") { $total += $script:ApproxLlamaGb }
        elseif ($item.Name -like "Qwen2.5*") { $total += $script:ApproxModelGb[$Paths.QwenSize] }
        elseif ($item.Name -like "llmfit*") { $total += 0.01 }
    }
    return [math]::Round($total, 1)
}

function Invoke-Capture {
    param([string]$Exe, [string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        return (& $Exe @Arguments 2>$null | Out-String)
    } finally {
        $ErrorActionPreference = $previous
    }
}

function Write-LlmfitInfo {
    param([string]$LlmfitExe, [string]$ModelName)
    Write-Host ""
    Write-Host "llmfit comparison (estimates fit/tok-s; 'llmfit bench' measures real tok/s):"
    try {
        $sysRaw = Invoke-Capture -Exe $LlmfitExe -Arguments @("system", "--json")
        $sysDoc = $sysRaw | ConvertFrom-Json
        $sysInfo = $sysDoc.system
        Write-Host ("  system: {0} | VRAM {1} GB (free {2} GB) | RAM free {3} GB | backend {4}" -f $sysInfo.gpu_name, $sysInfo.gpu_vram_gb, $sysInfo.gpu_available_gb, $sysInfo.available_ram_gb, $sysInfo.backend)
    } catch {
        Write-Host "  llmfit system --json failed"
    }
    if ($ModelName) {
        try {
            $recRaw = Invoke-Capture -Exe $LlmfitExe -Arguments @("recommend", "--json", "--models", $ModelName, "--limit", "1")
            $recDoc = $recRaw | ConvertFrom-Json
            $m = @($recDoc.models)[0]
            if ($m) {
                Write-Host ("  {0}: fit={1} | quant={2} | mem {3}/{4} GB | est {5} tok/s | context assumption {6}" -f $m.name, $m.fit_label, $m.best_quant, $m.memory_required_gb, $m.memory_available_gb, $m.estimated_tps, $m.effective_context_length)
            }
        } catch {
            Write-Host ("  llmfit recommend for '{0}' failed (catalog name may differ)" -f $ModelName)
        }
    }
}

function Install-Llmfit {
    param($Paths)
    $llmfitDir = Split-Path $Paths.LlmfitExe -Parent
    if (Find-LlmfitExe -LlmfitDir $llmfitDir) { Write-Host "  llmfit already installed."; return }
    if (-not (Test-Path $llmfitDir)) { New-Item -ItemType Directory -Path $llmfitDir -Force | Out-Null }
    $arch = "x86_64"
    if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { $arch = "aarch64" }
    $version = $script:Pins.LlmfitVersion
    $asset = "llmfit-$version-$arch-pc-windows-msvc.zip"
    $url = "https://github.com/AlexsJones/llmfit/releases/download/$version/$asset"
    $zip = Join-Path $env:TEMP $asset
    Write-Host "  Downloading llmfit $version ($asset)..."
    Invoke-Download -Url $url -Dest $zip
    Expand-Archive -Path $zip -DestinationPath $llmfitDir -Force
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    if (-not (Find-LlmfitExe -LlmfitDir $llmfitDir)) { throw "llmfit.exe missing after extraction." }
}

function Invoke-LlmfitBench {
    param([string]$LlmfitExe, [int]$Port, [string]$OutFile)
    $stdoutFile = Join-Path $env:TEMP "llmfit-bench-stdout.json"
    $stderrFile = Join-Path $env:TEMP "llmfit-bench-stderr.txt"
    Remove-Item $stdoutFile, $stderrFile -Force -ErrorAction SilentlyContinue
    $previousPort = $env:LLAMA_SERVER_PORT
    $env:LLAMA_SERVER_PORT = "$Port"
    try {
        $proc = Start-Process -FilePath $LlmfitExe -ArgumentList @("bench", "--provider", "llamacpp", "--json") -NoNewWindow -PassThru -Wait -RedirectStandardOutput $stdoutFile -RedirectStandardError $stderrFile
        $benchExit = $proc.ExitCode
    } finally {
        if ($null -eq $previousPort) { Remove-Item Env:LLAMA_SERVER_PORT -ErrorAction SilentlyContinue }
        else { $env:LLAMA_SERVER_PORT = $previousPort }
    }
    $raw = ""
    if (Test-Path $stdoutFile) { $raw = Get-Content -Path $stdoutFile -Raw -ErrorAction SilentlyContinue }
    $errText = ""
    if (Test-Path $stderrFile) { $errText = Get-Content -Path $stderrFile -Raw -ErrorAction SilentlyContinue }
    Remove-Item $stdoutFile, $stderrFile -Force -ErrorAction SilentlyContinue
    if ($benchExit -ne 0) {
        $hint = ""
        if ($errText) { $hint = ($errText.Trim() -split "`r?`n" | Select-Object -First 1) }
        Write-Warning "llmfit bench failed (exit $benchExit). $hint"
        return $null
    }
    if (-not $raw) { Write-Warning "llmfit bench returned no output."; return $null }
    $start = $raw.IndexOf("{"); $end = $raw.LastIndexOf("}")
    if ($start -lt 0 -or $end -le $start) { Write-Warning "llmfit bench returned no JSON."; return $null }
    $json = $raw.Substring($start, $end - $start + 1)
    if ($OutFile) { Set-Content -Path $OutFile -Value $json -Encoding UTF8 }
    try {
        $doc = $json | ConvertFrom-Json
        $r = $null
        if ($doc.PSObject.Properties.Name -contains "result" -and $doc.result) { $r = $doc.result }
        elseif ($doc.PSObject.Properties.Name -contains "results") { $r = @($doc.results)[0] }
        if ($r) {
            $modelName = ""
            if ($r.PSObject.Properties.Name -contains "model") { $modelName = $r.model }
            $summary = $null
            if ($r.PSObject.Properties.Name -contains "summary") { $summary = $r.summary }
            if ($summary -and ($summary.PSObject.Properties.Name -contains "avg_tps")) {
                Write-Host ("      llmfit bench: {0} | avg {1} tok/s (min {2}, max {3}, {4} runs)" -f $modelName, [math]::Round($summary.avg_tps, 1), [math]::Round($summary.min_tps, 1), [math]::Round($summary.max_tps, 1), $summary.num_runs)
            } else {
                $runs = @($r.runs)
                if ($runs.Count -gt 0) {
                    $avg = ($runs | ForEach-Object { $_.tps } | Measure-Object -Average).Average
                    Write-Host ("      llmfit bench: {0} | avg {1} tok/s ({2} runs)" -f $modelName, [math]::Round($avg, 1), $runs.Count)
                } else {
                    Write-Host "      llmfit bench: no runs"
                }
            }
        } else {
            Write-Host "      llmfit bench: no results"
        }
    } catch {
        Write-Host ("      llmfit bench JSON parse skipped (saved to {0})" -f $OutFile)
    }
    return $json
}

function Start-LlamaServerProcess {
    param($Paths, [string]$ModelPath, [int]$Port)
    return Start-Process -FilePath $Paths.LlamaServer -ArgumentList @("-m", $ModelPath, "-c", "16384", "-ngl", "99", "--host", "127.0.0.1", "--port", "$Port") -PassThru -WindowStyle Hidden
}

function Wait-LlamaServerReady {
    param($Process, [int]$Port, [int]$TimeoutSec = 180)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if ($Process.HasExited) { return $false }
        try {
            $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/health" -UseBasicParsing -TimeoutSec 2
            if ($resp.StatusCode -eq 200) { return $true }
        } catch { }
        Start-Sleep -Milliseconds 500
    }
    return $false
}

function Invoke-Benchmark {
    param($Paths, [string]$ModelFile, [int]$Port)
    $llmfitExe = Find-LlmfitExe -LlmfitDir (Split-Path $Paths.LlmfitExe -Parent)
    if (-not $llmfitExe) { throw "llmfit not installed. Run -Action Setup -UseLlmfit first." }
    if (-not (Test-Path $Paths.LlamaServer)) { throw "llama-server not installed. Run -Action Setup first." }
    if (-not $ModelFile) { $ModelFile = $Paths.QwenPath }
    if (-not (Test-Path -LiteralPath $ModelFile -PathType Leaf)) { throw "Model file not found: $ModelFile (pass a .gguf via -InputPath)." }
    $ModelFile = (Resolve-Path -LiteralPath $ModelFile).Path
    Write-Host ""
    Write-Host "=== llmfit real benchmark (llama-server + llmfit bench) ==="
    Write-Host ("Model: {0} | context: 16384 | port: {1}" -f $ModelFile, $Port)
    $server = Start-LlamaServerProcess -Paths $Paths -ModelPath $ModelFile -Port $Port
    try {
        if (-not (Wait-LlamaServerReady -Process $server -Port $Port)) { throw "llama-server did not become ready on port $Port." }
        $outFile = [IO.Path]::ChangeExtension($ModelFile, ".llmfit-bench.json")
        $null = Invoke-LlmfitBench -LlmfitExe $llmfitExe -Port $Port -OutFile $outFile
        Write-Host ("Saved: {0}" -f $outFile)
    } finally {
        if ($server) {
            try { if (-not $server.HasExited) { Stop-Process -Id $server.Id -Force } } catch { }
            try { $server.WaitForExit(5000) | Out-Null } catch { }
            if ($server.HasExited -eq $false) { Write-Warning "llama-server did not exit (pid $($server.Id))." }
        }
    }
}

function Write-CheckReport {
    param($Paths, $Hw, [string]$Target, [string]$ModelProfile, [switch]$UseLlmfit)
    Write-Host ""
    Write-Host ("Stack    : subtitle-raw-video-jp {0}" -f $script:StackVersion)
    Write-Host "=== Subtitle raw JP video - dry run ==="
    if ($Hw.GpuName) {
        Write-Host ("Hardware : GPU {0}, VRAM {1} MB, CUDA {2} | RAM {3} GB | CPU {4}" -f $Hw.GpuName, $Hw.VramMb, $Hw.CudaVersion, $Hw.RamGb, $Hw.Cpu)
    } else {
        Write-Host ("Hardware : no NVIDIA GPU detected (CPU only) | RAM {0} GB | CPU {1}" -f $Hw.RamGb, $Hw.Cpu)
    }
    Write-Host ("Tool home: {0} | free {1}: {2} GB" -f $Paths.ToolHome, $Hw.DriveLetter, $Hw.FreeGb)
    Write-Host ("Plan     : output subtitle '{0}' | profile '{1}'" -f $Target, $ModelProfile)
    Write-Host ""

    if ($Target -eq "ja") {
        Write-Host "Translation: skipped (Target = ja -> transcript only; no LLM download)."
    } else {
        $balSize = Get-TranslatorSize -VramMb $Hw.VramMb -ModelProfile "balanced"
        $quaSize = Get-TranslatorSize -VramMb $Hw.VramMb -ModelProfile "quality"
        $vramGb = [math]::Round($Hw.VramMb / 1024.0, 1)
        Write-Host "Model plan (ASR: faster-whisper-large-v3, word-level timestamps, no VAD, ~3 GB):"
        $balText = "Qwen2.5-$balSize-Instruct Q4_K_M (~$($script:ApproxModelGb[$balSize]) GB)"
        $quaText = "Qwen2.5-$quaSize-Instruct Q4_K_M (~$($script:ApproxModelGb[$quaSize]) GB)"
        if ($balSize -eq $quaSize) { $quaText = $quaText + " (same size at this VRAM tier)" }
        Write-Host ("  Default (balanced, recommended for this PC) : {0}" -f $balText)
        Write-Host ("  Higher quality (quality, slower/heavier)   : {0}" -f $quaText)
        if ($script:ApproxModelGb[$quaSize] -gt $vramGb -and $vramGb -gt 0) {
            Write-Host ("  Note: quality model needs ~{0} GB VRAM; this GPU has {1} GB -> partial CPU offload, much slower and more RAM." -f $script:ApproxModelGb[$quaSize], $vramGb)
        }
        Write-Host "  Target language is set with -Target <code> (e.g. en, vi); different targets reuse this multilingual model."
    }
    Write-Host ""

    $status = Get-ComponentStatus -Paths $Paths -Target $Target -UseLlmfit:$UseLlmfit
    Write-Host "Components:"
    $missing = 0
    foreach ($item in $status) {
        if ($item.Ok) { $mark = "[ OK ]" } else { $mark = "[MISS]"; $missing++ }
        Write-Host ("  {0} {1}  ->  {2}" -f $mark, $item.Name, $item.Detail)
    }
    $plannedGb = Get-PlannedDownloadGb -Paths $Paths -Status $status -Target $Target -Hw $Hw
    Write-Host ""
    if ($missing -eq 0) {
        Write-Host "Everything needed for Target '$Target' is installed."
    } else {
        Write-Host ("Missing components: {0} | estimated download: ~{1} GB" -f $missing, $plannedGb)
        if ($Hw.FreeGb -gt 0 -and $plannedGb -gt $Hw.FreeGb) {
            Write-Host ("WARNING: estimated download ({0} GB) exceeds free space on {1}: ({2} GB)." -f $plannedGb, $Hw.DriveLetter, $Hw.FreeGb)
        }
    }
    if ($UseLlmfit) {
        $llmfitExe = Find-LlmfitExe -LlmfitDir (Split-Path $Paths.LlmfitExe -Parent)
        if ($llmfitExe) {
            $modelName = ""
            if ($Target -ne "ja") { $modelName = "Qwen/Qwen2.5-$($Paths.QwenSize)-Instruct" }
            Write-LlmfitInfo -LlmfitExe $llmfitExe -ModelName $modelName
        } else {
            Write-Host ""
            Write-Host "llmfit: not installed -> run -Action Setup -UseLlmfit (or winget install --id AlexsJones.llmfit)."
        }
    }
    Write-Host ""
    Write-Host "Next:"
    Write-Host "  1) Confirm with the user before installing anything."
    Write-Host "  2) Preview setup without changes:"
    Write-Host ("     powershell -NoProfile -ExecutionPolicy Bypass -File `"{0}`" -Action Setup -DryRun -Target {1} -ModelProfile {2}" -f $PSCommandPath, $Target, $ModelProfile)
    Write-Host "  3) Install missing components (after confirmation):"
    Write-Host ("     powershell -NoProfile -ExecutionPolicy Bypass -File `"{0}`" -Action Setup -Target {1} -ModelProfile {2}" -f $PSCommandPath, $Target, $ModelProfile)
    Write-Host "  4) Run the pipeline:"
    Write-Host ("     powershell -NoProfile -ExecutionPolicy Bypass -File `"{0}`" -Action Run -InputPath `"<video>`" -Target {1} -ModelProfile {2}" -f $PSCommandPath, $Target, $ModelProfile)
    Write-Host "  Optional llmfit benchmark: add -UseLlmfit to Check/Setup/Run, or -Action Benchmark -InputPath <model.gguf>."
}

function Invoke-Download {
    param([string]$Url, [string]$Dest)
    $dir = Split-Path $Dest -Parent
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Write-Host "  download: $Url"
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        & $curl.Source -sSL --retry 3 -o $Dest $Url
        if ($LASTEXITCODE -ne 0) { throw "download failed: $Url" }
    } else {
        $previous = $ProgressPreference
        $ProgressPreference = "SilentlyContinue"
        try { Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing }
        finally { $ProgressPreference = $previous }
    }
    if (-not (Test-Path $Dest)) { throw "download produced no file: $Url" }
}

function Get-LlamaAssets {
    param($Hw)
    $build = $script:Pins.LlamaCppBuild
    if (-not $Hw.GpuName) {
        return @{ Bin = "llama-$build-bin-win-cpu-x64.zip"; Cudart = $null }
    }
    if ($Hw.CudaVersion -ge 13) {
        return @{ Bin = "llama-$build-bin-win-cuda-13.5-x64.zip"; Cudart = "cudart-llama-bin-win-cuda-13.5-x64.zip" }
    }
    return @{ Bin = "llama-$build-bin-win-vulkan-x64.zip"; Cudart = $null }
}

function Install-SubtitleEdit {
    if (Find-SubtitleEditExe) { Write-Host "  Subtitle Edit already installed."; return }
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        Write-Warning "winget not found. Install Subtitle Edit manually from https://github.com/SubtitleEdit/subtitleedit/releases"
        return
    }
    Write-Host "  Installing Subtitle Edit via winget (a UAC prompt may appear)..."
    & $winget.Source install --id Nikse.SubtitleEdit -e --accept-source-agreements --accept-package-agreements --silent
    if (-not (Find-SubtitleEditExe)) {
        Write-Warning "Subtitle Edit still not detected after winget. Install it manually, then re-run Setup."
    }
}

function Install-Seconv {
    param($Paths)
    if (Test-Path $Paths.Seconv) { Write-Host "  seconv already installed."; return }
    $seconvDir = Split-Path $Paths.Seconv -Parent
    if (-not (Test-Path $seconvDir)) { New-Item -ItemType Directory -Path $seconvDir -Force | Out-Null }
    $url = "https://github.com/SubtitleEdit/subtitleedit/releases/download/$($script:Pins.SeconvVersion)/$($script:Pins.SeconvAsset)"
    $zip = Join-Path $env:TEMP "seconv-$($script:Pins.SeconvVersion).zip"
    Invoke-Download -Url $url -Dest $zip
    Expand-Archive -Path $zip -DestinationPath $seconvDir -Force
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path $Paths.Seconv)) { throw "seconv.exe missing after extraction." }
}

function Install-AsrRuntime {
    param($Paths)
    $toolRoot = $Paths.ToolHome
    if (-not (Test-Path $toolRoot)) { New-Item -ItemType Directory -Path $toolRoot -Force | Out-Null }
    $venvDir = Join-Path $toolRoot "venv"
    if (-not (Test-Path (Join-Path $venvDir "Scripts\python.exe"))) {
        Write-Host "  Creating Python venv..."
        $python = Get-Command python -ErrorAction SilentlyContinue
        $py = Get-Command py -ErrorAction SilentlyContinue
        if ($python) { & $python.Source -m venv $venvDir }
        elseif ($py) { & $py.Source -3 -m venv $venvDir }
        else { throw "Python 3 not found. Install Python 3 (winget Python.Python.3.13) and re-run Setup." }
        if ($LASTEXITCODE -ne 0) { throw "python -m venv failed." }
    }
    $pyExe = $Paths.VenvPython
    if (-not (Test-PythonDeps -VenvPython $pyExe)) {
        Write-Host "  Installing faster-whisper + CUDA runtime libs..."
        & $pyExe -m pip install --disable-pip-version-check faster-whisper nvidia-cublas-cu12 nvidia-cudnn-cu12 "av<16"
        if ($LASTEXITCODE -ne 0) { throw "pip install failed." }
    }
    Copy-Item -Path (Join-Path $PSScriptRoot "transcribe.py") -Destination $Paths.TranscribePy -Force
    $cmdLines = @(
        "@echo off",
        ('"' + $Paths.VenvPython + '" "' + $Paths.TranscribePy + '" %*')
    )
    Set-Content -Path (Join-Path $toolRoot "transcribe.cmd") -Value ($cmdLines -join "`r`n") -Encoding ASCII
    $modelMarker = Join-Path $Paths.LargeV3Dir "model.bin"
    if (-not (Test-Path $modelMarker)) {
        Write-Host "  Downloading faster-whisper-large-v3 (~3 GB)..."
        $scriptPath = Join-Path $env:TEMP "subtitle-raw-video-jp-largev3.py"
        $code = "from huggingface_hub import snapshot_download`nsnapshot_download('$($script:Pins.WhisperModel)', local_dir=r'$($Paths.LargeV3Dir)')`n"
        Set-Content -Path $scriptPath -Value $code -Encoding ASCII
        & $pyExe $scriptPath
        $dlExit = $LASTEXITCODE
        Remove-Item $scriptPath -Force -ErrorAction SilentlyContinue
        if ($dlExit -ne 0) { throw "faster-whisper-large-v3 model download failed." }
    }
}

function Install-Translator {
    param($Paths, $Hw)
    if (-not (Test-Path $Paths.LlamaServer)) {
        $pair = Get-LlamaAssets -Hw $Hw
        $llamaDir = Split-Path $Paths.LlamaServer -Parent
        if (-not (Test-Path $llamaDir)) { New-Item -ItemType Directory -Path $llamaDir -Force | Out-Null }
        $base = "https://github.com/ggml-org/llama.cpp/releases/download/$($script:Pins.LlamaCppBuild)"
        $zip = Join-Path $env:TEMP "llama-raw-video-jp-bin.zip"
        Write-Host "  Downloading llama.cpp ($($pair.Bin))..."
        Invoke-Download -Url "$base/$($pair.Bin)" -Dest $zip
        Expand-Archive -Path $zip -DestinationPath $llamaDir -Force
        Remove-Item $zip -Force -ErrorAction SilentlyContinue
        if ($pair.Cudart) {
            $zip2 = Join-Path $env:TEMP "llama-raw-video-jp-cudart.zip"
            Write-Host "  Downloading llama.cpp CUDA runtime ($($pair.Cudart))..."
            Invoke-Download -Url "$base/$($pair.Cudart)" -Dest $zip2
            Expand-Archive -Path $zip2 -DestinationPath $llamaDir -Force
            Remove-Item $zip2 -Force -ErrorAction SilentlyContinue
        }
        if (-not (Test-Path $Paths.LlamaServer)) { throw "llama-server.exe missing after extraction." }
    }
    if (-not (Test-Path $Paths.QwenPath)) {
        $size = $Paths.QwenSize
        Write-Host "  Downloading Qwen2.5-$size-Instruct Q4_K_M (~$($script:ApproxModelGb[$size]) GB)..."
        $url = "https://huggingface.co/bartowski/Qwen2.5-${size}-Instruct-GGUF/resolve/main/$($Paths.QwenFile)"
        Invoke-Download -Url $url -Dest $Paths.QwenPath
    }
}

function Invoke-Setup {
    param($Paths, $Hw, [string]$Target, [string]$ModelProfile, [switch]$UseLlmfit)
    if ($DryRun) {
        Write-Host ""
        Write-Host "DryRun: no changes were made. Planned setup:"
        Write-CheckReport -Paths $Paths -Hw $Hw -Target $Target -ModelProfile $ModelProfile -UseLlmfit:$UseLlmfit
        return
    }
    Write-Host ""
    Write-Host "=== Setting up subtitle pipeline (target '$Target', profile '$ModelProfile') ==="
    Install-SubtitleEdit
    Install-Seconv -Paths $Paths
    Install-AsrRuntime -Paths $Paths
    if ($Target -ne "ja") {
        Install-Translator -Paths $Paths -Hw $Hw
    } else {
        Write-Host "  Target 'ja': skipping llama.cpp + translation model."
    }
    if ($UseLlmfit) {
        Install-Llmfit -Paths $Paths
    }
    Write-Host ""
    Write-Host "=== Setup finished - current status ==="
    Write-CheckReport -Paths $Paths -Hw $Hw -Target $Target -ModelProfile $ModelProfile -UseLlmfit:$UseLlmfit
}

function Get-CueCount {
    param([string]$Path)
    $text = [IO.File]::ReadAllText($Path)
    $text = $text.TrimStart([char]0xFEFF).Trim()
    if (-not $text) { return 0 }
    return ($text -split '\r?\n\r?\n').Count
}

function Invoke-Run {
    param($Paths, $Hw, [string]$Target, [string]$ModelProfile, [string]$InputFile, [int]$Port, [string]$Synopsis, [switch]$OpenInSubtitleEdit, [switch]$UseLlmfit)
    Write-Host ""
    Write-Host "=== Subtitle raw JP video: run ==="
    if (-not $InputFile -or -not (Test-Path -LiteralPath $InputFile -PathType Leaf)) {
        throw "Input video not found: $InputFile (pass -InputPath)."
    }
    $InputFile = (Resolve-Path -LiteralPath $InputFile).Path
    Write-Host ("Input: {0}" -f $InputFile)
    Write-Host ("Target: {0} | profile: {1} | model: Qwen2.5-{2}" -f $Target, $ModelProfile, $Paths.QwenSize)

    $outDir = Split-Path $InputFile -Parent
    $stem = [IO.Path]::GetFileNameWithoutExtension($InputFile)
    $jaSrt = Join-Path $outDir "$stem.ja.srt"

    Write-Host "[1/5] Transcribing Japanese audio (large-v3, word-level timestamps, no VAD, CUDA)..."
    & $Paths.VenvPython $Paths.TranscribePy $InputFile -o $jaSrt --model $Paths.LargeV3Dir
    if ($LASTEXITCODE -ne 0) { throw "Transcription failed." }
    if (-not (Test-Path $jaSrt)) { throw "Transcription produced no SRT: $jaSrt" }
    Write-Host "[2/5] Cues built from word timestamps + VAD gap recovery (filters/lead/hold/gap/min/max)."

    $finalSrt = $jaSrt
    if ($Target -ne "ja") {
        $finalName = "$stem.$Target.srt"
        $finalSrt = Join-Path $outDir $finalName
        Write-Host "[3/5] Translating JA -> $Target (local LLM Qwen2.5-$($Paths.QwenSize))..."
        $server = Start-Process -FilePath $Paths.LlamaServer -ArgumentList @("-m", $Paths.QwenPath, "-c", "16384", "-ngl", "99", "--host", "127.0.0.1", "--port", "$Port") -PassThru -WindowStyle Hidden
        try {
            $deadline = (Get-Date).AddSeconds(180)
            $ready = $false
            while ((Get-Date) -lt $deadline) {
                if ($server.HasExited) { break }
                try {
                    $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/health" -UseBasicParsing -TimeoutSec 2
                    if ($resp.StatusCode -eq 200) { $ready = $true; break }
                } catch { }
                Start-Sleep -Milliseconds 500
            }
            if (-not $ready) { throw "llama-server did not become ready on port $Port." }
            if ($UseLlmfit) {
                $llmfitExe = Find-LlmfitExe -LlmfitDir (Split-Path $Paths.LlmfitExe -Parent)
                if ($llmfitExe) {
                    Write-Host "      llmfit benchmark (real tok/s)..."
                    $benchOut = Join-Path $outDir "$stem.llmfit-bench.json"
                    $null = Invoke-LlmfitBench -LlmfitExe $llmfitExe -Port $Port -OutFile $benchOut
                } else {
                    Write-Warning "llmfit not installed; skipping benchmark (run -Action Setup -UseLlmfit)."
                }
            }
            Push-Location $outDir
            try {
                & $Paths.Seconv $jaSrt subrip "--translate-from:ja" "--translate-to:$Target" "--translate-engine:llamacpp-advanced" "--translate-url:http://127.0.0.1:$Port" "--translate-model:$($Paths.QwenFile)" "--translate-batch-size:1" "--translate-history:10" "--translate-formality:informal" "--translate-synopsis:$Synopsis" "--no-language-suffix" "--output-filename:$finalName" "--overwrite"
                $translateExit = $LASTEXITCODE
            } finally { Pop-Location }
            if ($translateExit -ne 0 -or -not (Test-Path $finalSrt)) { throw "Translation failed." }
            $srcCount = Get-CueCount -Path $jaSrt
            $dstCount = Get-CueCount -Path $finalSrt
            if ($srcCount -ne $dstCount) {
                Write-Warning "Cue count mismatch: source=$srcCount translated=$dstCount. Review the file."
            } else {
                Write-Host ("      cues: {0} (matches source)" -f $dstCount)
            }
        } finally {
            if ($server) {
                try { if (-not $server.HasExited) { Stop-Process -Id $server.Id -Force } } catch { }
                try { $server.WaitForExit(5000) | Out-Null } catch { }
                if ($server.HasExited -eq $false) { Write-Warning "llama-server did not exit (pid $($server.Id))." }
            }
        }
    } else {
        Write-Host "[3/5] Target is 'ja' - skipping translation (transcript only)."
    }

    Write-Host "[4/5] Fixing common timing errors..."
    try {
        & $Paths.Seconv $finalSrt subrip --fix-common-errors-rules:FixLongDisplayTimes,FixShortDisplayTimes,FixShortGaps,FixOverlappingDisplayTimes --overwrite 2>$null | Out-Null
    } catch { Write-Warning "Timing FCE step failed." }

    Write-Host "[5/5] Linting..."
    $lintText = & $Paths.Seconv lint $finalSrt 2>&1 | Out-String
    $lintCount = "?"
    if ($lintText -match "(\d+) issue\(s\)") { $lintCount = $Matches[1] }
    Write-Host ("      lint issues: {0}" -f $lintCount)

    if ($OpenInSubtitleEdit) {
        $seExe = Find-SubtitleEditExe
        if ($seExe) { Start-Process -FilePath $seExe -ArgumentList ('"' + $finalSrt + '"') | Out-Null }
        else { Write-Warning "Subtitle Edit not found; open the SRT manually." }
    }
    Write-Host "DONE: $finalSrt"
}


# ---- dispatch ----
$resolvedTarget = Resolve-Target -Value $Target
$hw = Get-Hardware -ToolHome $ToolHome
$paths = Get-PathsPlan -ToolHome $ToolHome -ModelProfile $ModelProfile -VramMb $hw.VramMb

switch ($Action) {
    "Check" {
        Write-CheckReport -Paths $paths -Hw $hw -Target $resolvedTarget -ModelProfile $ModelProfile -UseLlmfit:$UseLlmfit
    }
    "Setup" {
        Invoke-Setup -Paths $paths -Hw $hw -Target $resolvedTarget -ModelProfile $ModelProfile -UseLlmfit:$UseLlmfit
    }
    "Run" {
        Invoke-Run -Paths $paths -Hw $hw -Target $resolvedTarget -ModelProfile $ModelProfile -InputFile $InputPath -Port $Port -Synopsis $Synopsis -OpenInSubtitleEdit:$OpenInSubtitleEdit -UseLlmfit:$UseLlmfit
    }
    "Benchmark" {
        Invoke-Benchmark -Paths $paths -ModelFile $InputPath -Port $Port
    }
}
