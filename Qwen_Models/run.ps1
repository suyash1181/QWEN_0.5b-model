param(
    [ValidateSet('menu','1bit','2bit','4bit','8bit','16bit','32bit')]
    [string]$Precision = 'menu',
    [switch]$Gpu,
    [switch]$Npu
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'Continue'

$models = @{
    '1bit' = @{
        File = 'Qwen2.5-0.5B-Instruct-IQ1_M.gguf'; Port = 8101
        NpuCompatible = $false
        Size = 317974560L; Sha256 = '4b7f1938adcdd2c3ac3995f3b5d099d8a93924cc24a332dddf01b8dbde1016bd'
        Url = 'https://huggingface.co/ThomasBaruzier/Qwen2.5-0.5B-Instruct-GGUF/resolve/fc06d32521c8a59d32ff9c1a246d2040c2fbfcd3/Qwen2.5-0.5B-Instruct-IQ1_M.gguf'
    }
    '2bit' = @{
        File = 'Qwen2.5-0.5B-Instruct-Q2_K.gguf'; Port = 8103
        NpuCompatible = $false
        Size = 338607520L; Sha256 = 'c929ba8be98f584d0872923e373bda0da8a261eae05dd362590c9792adfc76d2'
        Url = 'https://huggingface.co/bartowski/Qwen2.5-0.5B-Instruct-GGUF/resolve/41ba88dbac95fed2528c92514c131d73eb5a174b/Qwen2.5-0.5B-Instruct-Q2_K.gguf'
    }
    '4bit' = @{
        File = 'Qwen2.5-0.5B-Instruct-Q4_K_M.gguf'; Port = 8104
        NpuCompatible = $true
        Size = 397808192L; Sha256 = '6eb923e7d26e9cea28811e1a8e852009b21242fb157b26149d3b188f3a8c8653'
        Url = 'https://huggingface.co/bartowski/Qwen2.5-0.5B-Instruct-GGUF/resolve/41ba88dbac95fed2528c92514c131d73eb5a174b/Qwen2.5-0.5B-Instruct-Q4_K_M.gguf'
    }
    '8bit' = @{
        File = 'Qwen2.5-0.5B-Instruct-Q8_0.gguf'; Port = 8105
        NpuCompatible = $true
        Size = 531068480L; Sha256 = '25130a98aa782284a7dabea0c23245b2fd371ed47244e79d78b8ec23245fdf96'
        Url = 'https://huggingface.co/bartowski/Qwen2.5-0.5B-Instruct-GGUF/resolve/41ba88dbac95fed2528c92514c131d73eb5a174b/Qwen2.5-0.5B-Instruct-Q8_0.gguf'
    }
    '16bit' = @{
        File = 'Qwen2.5-0.5B-Instruct-F16.gguf'; Port = 8106
        NpuCompatible = $true
        Size = 994156864L; Sha256 = 'f1ad9d1174ce6ab47b584d522634c47e411b75bffdffd9a4e106e21e882392e5'
        Url = 'https://huggingface.co/bartowski/Qwen2.5-0.5B-Instruct-GGUF/resolve/41ba88dbac95fed2528c92514c131d73eb5a174b/Qwen2.5-0.5B-Instruct-f16.gguf'
    }
}

function Test-VerifiedFile([string]$Path, [long]$Size, [string]$Sha256) {
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    if ((Get-Item -LiteralPath $Path).Length -ne $Size) { return $false }
    if ($Sha256) {
        $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
        if ($actual -ne $Sha256) { return $false }
    }
    return $true
}

function Get-VerifiedDownload([string]$Path, [string]$Url, [long]$Size, [string]$Sha256, [string]$Label) {
    if (Test-VerifiedFile -Path $Path -Size $Size -Sha256 $Sha256) {
        Write-Host "$Label is already present."
        return
    }

    $partial = "$Path.download"
    Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
    Write-Host ("Downloading {0} ({1:N0} MB). This can take a while; keep this window open." -f $Label, ($Size / 1MB))
    try {
        $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
        if ($curl) {
            & $curl.Source --fail --location --retry 3 --retry-delay 2 --output $partial $Url
            if ($LASTEXITCODE -ne 0) { throw "curl exited with code $LASTEXITCODE" }
        } else {
            Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $partial -TimeoutSec 0
        }

        if (!(Test-VerifiedFile -Path $partial -Size $Size -Sha256 $Sha256)) {
            throw 'Downloaded file did not match the published size or SHA-256 checksum.'
        }
        Move-Item -LiteralPath $partial -Destination $Path -Force
    } catch {
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
        throw ("Could not download {0}. Check the internet connection and free disk space, then start again. Details: {1}" -f $Label, $_.Exception.Message)
    }
}

function Ensure-Runtime([ValidateSet('CPU','GPU','NPU')][string]$Device) {
    $runtimeName = switch ($Device) {
        'CPU' { 'runtime' }
        'GPU' { 'runtime-cuda-13.5' }
        'NPU' { 'runtime-openvino-2026.5.1' }
    }
    $runtime = Join-Path $PSScriptRoot $runtimeName
    $server = Join-Path $runtime 'llama-server.exe'
    $quantizer = Join-Path $runtime 'llama-quantize.exe'
    $marker = Join-Path $runtime '.runtime-ready'
    if ((Test-Path -LiteralPath $server) -and (Test-Path -LiteralPath $quantizer)) {
        if ($Device -eq 'CPU' -or (Test-Path -LiteralPath $marker)) { return $runtime }
    }

    New-Item -ItemType Directory -Path $runtime -Force | Out-Null
    if ($Device -eq 'CPU') {
        $archive = Join-Path $runtime 'llama-b13465-bin-win-cpu-x64.zip'
        Get-VerifiedDownload -Path $archive `
            -Url 'https://github.com/ggml-org/llama.cpp/releases/download/b13465/llama-b13465-bin-win-cpu-x64.zip' `
            -Size 27690439L -Sha256 '0561a1aa8ec8f4ae3417f272be7ff2b9071460ba9e2baefce8b48203cdd33be5' `
            -Label 'llama.cpp CPU runtime'
        Expand-Archive -LiteralPath $archive -DestinationPath $runtime -Force
    } elseif ($Device -eq 'GPU') {
        $archive = Join-Path $runtime 'llama-b13465-bin-win-cuda-13.5-x64.zip'
        Get-VerifiedDownload -Path $archive `
            -Url 'https://github.com/ggml-org/llama.cpp/releases/download/b13465/llama-b13465-bin-win-cuda-13.5-x64.zip' `
            -Size 233089908L -Sha256 'af606b137d93c491b9c9cc3620d70ca9a7fb5e81736a6c503b55c88a98aac041' `
            -Label 'llama.cpp CUDA runtime'
        Expand-Archive -LiteralPath $archive -DestinationPath $runtime -Force

        $cudaRuntime = Join-Path $runtime 'cudart-llama-bin-win-cuda-13.5-x64.zip'
        Get-VerifiedDownload -Path $cudaRuntime `
            -Url 'https://github.com/ggml-org/llama.cpp/releases/download/b13465/cudart-llama-bin-win-cuda-13.5-x64.zip' `
            -Size 426314199L -Sha256 'c2bf4cc202bfbaaa7a0b75f5082457c3811326947bb216059b72839d844e9cba' `
            -Label 'CUDA runtime libraries'
        Expand-Archive -LiteralPath $cudaRuntime -DestinationPath $runtime -Force
    } else {
        $archive = Join-Path $runtime 'llama-b13465-bin-win-openvino-2026.5.1-x64.zip'
        Get-VerifiedDownload -Path $archive `
            -Url 'https://github.com/ggml-org/llama.cpp/releases/download/b13465/llama-b13465-bin-win-openvino-2026.5.1-x64.zip' `
            -Size 110623113L -Sha256 '40306f3a8ad7997c9ffbbe1eb749ac12649a4f947f0a122f59efc5e412e1225c' `
            -Label 'llama.cpp OpenVINO NPU runtime'
        Expand-Archive -LiteralPath $archive -DestinationPath $runtime -Force
    }
    if (!(Test-Path -LiteralPath $server) -or !(Test-Path -LiteralPath $quantizer)) {
        throw "The $Device runtime archive did not contain the server and quantizer executables."
    }
    New-Item -ItemType File -Path $marker -Force | Out-Null
    Get-ChildItem -LiteralPath $runtime -Filter '*.zip' -File | Remove-Item -Force
    return $runtime
}

if ($Precision -eq 'menu') {
    Write-Host 'Qwen2.5-0.5B-Instruct'
    Write-Host '1  1-bit IQ1_M (experimental)'
    Write-Host '2  2-bit Q2_K'
    Write-Host '3  4-bit Q4_K_M (recommended)'
    Write-Host '4  8-bit Q8_0'
    Write-Host '5  16-bit FP16'
    Write-Host '6  32-bit FP32 (converted from FP16)'
    $choice = Read-Host 'Choose a version (1-6)'
    $choices = @{'1'='1bit'; '2'='2bit'; '3'='4bit'; '4'='8bit'; '5'='16bit'; '6'='32bit'}
    if (!$choices.ContainsKey($choice)) { exit 1 }
    $Precision = $choices[$choice]
}

$deviceMode = if ($Npu) { 'NPU' } elseif ($Gpu) { 'GPU' } else { 'CPU' }
if ($Gpu -and $Npu) { throw 'Choose either NVIDIA GPU or NPU acceleration, not both.' }
if ($Npu -and $Precision -notin @('4bit','8bit','16bit')) {
    throw 'This OpenVINO NPU build supports the 4-bit, 8-bit, and FP16 model choices only.'
}
$runtimeDir = Ensure-Runtime -Device $deviceMode

if ($Precision -eq '32bit') {
    $sourceSpec = $models['16bit']
    $source = Join-Path $PSScriptRoot $sourceSpec.File
    Get-VerifiedDownload -Path $source -Url $sourceSpec.Url -Size $sourceSpec.Size `
        -Sha256 $sourceSpec.Sha256 -Label '16-bit source model for FP32 conversion'

    $model = Join-Path $PSScriptRoot 'Qwen2.5-0.5B-Instruct-F32.gguf'
    $expectedF32Size = 1982084896L
    if (!(Test-VerifiedFile -Path $model -Size $expectedF32Size -Sha256 '')) {
        $partial = "$model.download"
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
        Write-Host 'Converting the FP16 model to FP32. This needs about 2 GB of additional free disk space.'
        & (Join-Path $runtimeDir 'llama-quantize.exe') $source $partial 'F32' '8'
        if ($LASTEXITCODE -ne 0 -or !(Test-VerifiedFile -Path $partial -Size $expectedF32Size -Sha256 '')) {
            Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
            throw 'FP32 conversion failed. Free about 2 GB of disk space and try again.'
        }
        Move-Item -LiteralPath $partial -Destination $model -Force
    }
    $fileName = 'Qwen2.5-0.5B-Instruct-F32.gguf'
    $port = 8107
} else {
    $spec = $models[$Precision]
    $model = Join-Path $PSScriptRoot $spec.File
    Get-VerifiedDownload -Path $model -Url $spec.Url -Size $spec.Size `
        -Sha256 $spec.Sha256 -Label $Precision
    $fileName = $spec.File
    $port = $spec.Port
}

$url = "http://127.0.0.1:$port"
$existing = $null
try { $existing = Invoke-RestMethod "$url/props" -TimeoutSec 2 } catch {}
if ($existing) {
    if ([IO.Path]::GetFileName($existing.model_path) -ne $fileName) { throw "Port $port is in use by a different model." }
    Start-Process $url
    exit 0
}

$contextSize = if ($Npu) { 4096 } else { 32768 }
$offloadArgs = if ($Gpu) { '-ngl 99' } elseif ($Npu) { '' } else { '-ngl 0' }
$arguments = "-m `"$model`" --host 127.0.0.1 --port $port --offline $offloadArgs -np 1 -c $contextSize -n 512 --context-shift --temp 0.35 --top-p 0.9 --top-k 40 --min-p 0.05 --repeat-penalty 1.12 --repeat-last-n 128 --dry-multiplier 0.8 --dry-allowed-length 4 --dry-penalty-last-n 128"
$oldDevice = $env:GGML_OPENVINO_DEVICE
$oldCache = $env:GGML_OPENVINO_COMPILED_MODEL_CACHE_DIR
try {
    if ($Npu) {
        $env:GGML_OPENVINO_DEVICE = 'NPU'
        $cache = Join-Path $PSScriptRoot 'openvino-cache'
        New-Item -ItemType Directory -Path $cache -Force | Out-Null
        $env:GGML_OPENVINO_COMPILED_MODEL_CACHE_DIR = $cache
    }
    $serverProcess = Start-Process -FilePath (Join-Path $runtimeDir 'llama-server.exe') -ArgumentList $arguments -WindowStyle Minimized -PassThru
} finally {
    if ($null -eq $oldDevice) { Remove-Item Env:GGML_OPENVINO_DEVICE -ErrorAction SilentlyContinue } else { $env:GGML_OPENVINO_DEVICE = $oldDevice }
    if ($null -eq $oldCache) { Remove-Item Env:GGML_OPENVINO_COMPILED_MODEL_CACHE_DIR -ErrorAction SilentlyContinue } else { $env:GGML_OPENVINO_COMPILED_MODEL_CACHE_DIR = $oldCache }
}
if ($Npu) { Write-Host 'Starting on the Intel NPU. First load compiles the model and may take a few minutes.' }
elseif ($Gpu) { Write-Host 'Starting with NVIDIA CUDA layer offload.' }
else { Write-Host 'Starting on the CPU.' }
Write-Host 'Keep the minimized llama-server window open while chatting.'
for ($i = 0; $i -lt 300; $i++) {
    if ($serverProcess.HasExited) {
        if ($Gpu) { throw 'The CUDA server exited. Check that the NVIDIA driver is current and turn GPU mode off to use CPU.' }
        if ($Npu) { throw 'The NPU server exited. Check the Intel NPU driver and supported hardware; the model may also be unsupported on this NPU.' }
        throw 'The model server exited. Check its window for details.'
    }
    try {
        if ((Invoke-RestMethod "$url/health" -TimeoutSec 2).status -eq 'ok') {
            Start-Process $url
            exit 0
        }
    } catch {}
    Start-Sleep -Seconds 1
}
if ($Npu) { throw 'NPU model loading timed out. The first compile can take several minutes; check the server window.' }
throw 'Model loading timed out. Check the server window and available RAM.'


