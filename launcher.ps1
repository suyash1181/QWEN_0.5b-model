$ErrorActionPreference = 'Stop'
$webPort = 8130
$base = 'http://127.0.0.1:{0}' -f $webPort
$launchPage = Join-Path $PSScriptRoot 'launcher.html'
$runScript = Join-Path $PSScriptRoot 'Qwen_Models\run.ps1'

function Send-Response([System.IO.Stream]$Stream, [int]$Code, [string]$Reason, [string]$ContentType, [string]$Body) {
    $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
    $headers = "HTTP/1.1 $Code $Reason`r`nContent-Type: $ContentType; charset=utf-8`r`nContent-Length: $($bodyBytes.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($headers)
    $Stream.Write($headerBytes, 0, $headerBytes.Length)
    if ($bodyBytes.Length -gt 0) { $Stream.Write($bodyBytes, 0, $bodyBytes.Length) }
    $Stream.Flush()
}

function New-JsonResponse([string]$Message) {
    return (ConvertTo-Json -Compress -InputObject @{ error = $Message })
}

if (!(Test-Path -LiteralPath $launchPage) -or !(Test-Path -LiteralPath $runScript)) {
    throw 'Launcher files are missing. Extract the full project ZIP, then run start.bat again.'
}

$nvidiaDetected = $false
$intelNpuDetected = $false
$amdNpuDetected = $false
try {
    $videoDevices = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
    $nvidiaDetected = [bool]($videoDevices | Where-Object { $_.Name -match 'NVIDIA' } | Select-Object -First 1)
} catch {}
try {
    $pnpDevices = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop)
    $intelNpuDetected = [bool]($pnpDevices | Where-Object { $_.Manufacturer -match 'Intel' -and $_.Name -match 'NPU|AI Boost' } | Select-Object -First 1)
    $amdNpuDetected = [bool]($pnpDevices | Where-Object { $_.Manufacturer -match 'AMD' -and $_.Name -match 'NPU|XDNA|AI Boost' } | Select-Object -First 1)
} catch {}

$html = Get-Content -LiteralPath $launchPage -Raw -Encoding UTF8
$html = $html.Replace('{{NVIDIA_DETECTED}}', $nvidiaDetected.ToString().ToLowerInvariant())
$html = $html.Replace('{{INTEL_NPU_DETECTED}}', $intelNpuDetected.ToString().ToLowerInvariant())
$html = $html.Replace('{{AMD_NPU_DETECTED}}', $amdNpuDetected.ToString().ToLowerInvariant())

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $webPort)
try {
    $listener.Start()
} catch {
    throw "Could not open the local launcher page on $base. Close any older launcher window and try again."
}

$selection = $null
try {
    Start-Process "$base/"
    while ($null -eq $selection) {
        $client = $listener.AcceptTcpClient()
        $stream = $client.GetStream()
        $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::ASCII, $false, 4096, $true)
        try {
            $request = $reader.ReadLine()
            if ([string]::IsNullOrWhiteSpace($request)) { continue }
            $parts = $request.Split(' ')
            $method = $parts[0]
            $path = $parts[1]
            $headers = @{}
            while ($true) {
                $line = $reader.ReadLine()
                if ([string]::IsNullOrEmpty($line)) { break }
                $separator = $line.IndexOf(':')
                if ($separator -gt 0) { $headers[$line.Substring(0, $separator).Trim().ToLowerInvariant()] = $line.Substring($separator + 1).Trim() }
            }

            if ($method -eq 'GET' -and $path -eq '/') {
                Send-Response -Stream $stream -Code 200 -Reason 'OK' -ContentType 'text/html' -Body $html
            } elseif ($method -eq 'GET' -and $path -eq '/favicon.ico') {
                Send-Response -Stream $stream -Code 204 -Reason 'No Content' -ContentType 'text/plain' -Body ''
            } elseif ($method -eq 'POST' -and $path -eq '/launch') {
                $length = 0
                if ($headers.ContainsKey('content-length')) { $length = [int]$headers['content-length'] }
                if ($length -lt 1 -or $length -gt 4096) {
                    Send-Response -Stream $stream -Code 400 -Reason 'Bad Request' -ContentType 'application/json' -Body (New-JsonResponse 'Invalid launcher request.')
                    continue
                }
                $bodyChars = New-Object char[] $length
                $bodyRead = 0
                while ($bodyRead -lt $length) {
                    $count = $reader.Read($bodyChars, $bodyRead, $length - $bodyRead)
                    if ($count -le 0) { break }
                    $bodyRead += $count
                }
                if ($bodyRead -ne $length) {
                    Send-Response -Stream $stream -Code 400 -Reason 'Bad Request' -ContentType 'application/json' -Body (New-JsonResponse 'Request was incomplete.')
                    continue
                }
                $requestData = (-join $bodyChars) | ConvertFrom-Json
                $validPrecisions = @('1bit','2bit','4bit','8bit','16bit','32bit')
                if ($requestData.precision -notin $validPrecisions) {
                    Send-Response -Stream $stream -Code 400 -Reason 'Bad Request' -ContentType 'application/json' -Body (New-JsonResponse 'Choose one of the listed model formats.')
                    continue
                }
                if ($requestData.gpu -and $requestData.npu) {
                    Send-Response -Stream $stream -Code 400 -Reason 'Bad Request' -ContentType 'application/json' -Body (New-JsonResponse 'Choose either GPU or NPU acceleration.')
                    continue
                }
                if ($requestData.gpu -and !$nvidiaDetected) {
                    Send-Response -Stream $stream -Code 400 -Reason 'Bad Request' -ContentType 'application/json' -Body (New-JsonResponse 'No NVIDIA GPU was detected on this PC.')
                    continue
                }
                if ($requestData.npu -and (!$intelNpuDetected -or $requestData.precision -notin @('4bit','8bit','16bit'))) {
                    Send-Response -Stream $stream -Code 400 -Reason 'Bad Request' -ContentType 'application/json' -Body (New-JsonResponse 'Intel NPU mode needs a detected Intel NPU and a 4-bit, 8-bit, or FP16 model.')
                    continue
                }

                $selection = $requestData
                $response = '{"ok":true}'
                Send-Response -Stream $stream -Code 200 -Reason 'OK' -ContentType 'application/json' -Body $response
            } else {
                Send-Response -Stream $stream -Code 404 -Reason 'Not Found' -ContentType 'text/plain' -Body 'Not found.'
            }
        } finally {
            $reader.Dispose()
            $client.Close()
        }
    }
} finally {
    $listener.Stop()
}

$runOptions = @{
    Precision = [string]$selection.precision
    Gpu = [bool]$selection.gpu
    Npu = [bool]$selection.npu
}
& $runScript @runOptions

