# Downloads whisper.cpp (local speech-to-text, MIT) and its English model into
# %LOCALAPPDATA%\QuestTable\whisper, for the Round Table's mic button. Files
# already there are skipped. Audio never leaves the PC.
#
#   powershell -ExecutionPolicy Bypass -File tool\install_whisper.ps1
#
# Model: ggml-base.en (~148 MB, OpenAI Whisper weights, MIT). For better accuracy
# at ~3x the time, pass -Model small.en (~466 MB).
param([string]$Model = 'base.en')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Join-Path $env:LOCALAPPDATA 'QuestTable\whisper'
New-Item -ItemType Directory -Force $root | Out-Null

# The CPU build from github.com/ggml-org/whisper.cpp releases (tag b5907: the
# newest release that ships Windows binaries).
$cli = Get-ChildItem $root -Recurse -Filter 'whisper-cli.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $cli) {
  $zip = Join-Path $env:TEMP 'whisper-bin-x64.zip'
  Invoke-WebRequest 'https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-bin-x64.zip' -OutFile $zip
  Expand-Archive $zip -DestinationPath (Join-Path $root 'bin') -Force
  Remove-Item $zip
  $cli = Get-ChildItem $root -Recurse -Filter 'whisper-cli.exe' | Select-Object -First 1
}

$file = Join-Path $root "ggml-$Model.bin"
if (-not (Test-Path $file)) {
  Invoke-WebRequest "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$Model.bin" -OutFile $file
}
Write-Output "whisper ready: $($cli.FullName)"
Write-Output "model ready: $file"
