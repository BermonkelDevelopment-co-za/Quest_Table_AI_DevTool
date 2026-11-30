# Downloads Piper (local neural text-to-speech, MIT) and the Round Table's
# voices into %LOCALAPPDATA%\QuestTable\piper. Run again to add voices; files
# already there are skipped. Without Piper the Round Table uses Windows' own
# voices.
#
#   powershell -ExecutionPolicy Bypass -File tool\install_piper.ps1
#
# Voices come from https://huggingface.co/rhasspy/piper-voices. Only voices
# whose training data is public domain are listed (see each voice's MODEL_CARD),
# and only ones this Piper release can read: newer voices (joe, mike, cori,
# northern_english_male, sam) use multi-character phonemes and fail with
# '"aI" is not a single codepoint'. Also fine: en_US-kristin-medium.
param(
  [string[]]$Voices = @(
    'en_US-norman-medium',
    'en_US-john-medium',
    'en_US-bryce-medium'
  )
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Join-Path $env:LOCALAPPDATA 'QuestTable\piper'
New-Item -ItemType Directory -Force (Join-Path $root 'voices') | Out-Null

# Piper itself: the last release of github.com/rhasspy/piper (MIT; the repo is
# archived, its successor piper1-gpl is GPL and Python-only).
$exe = Join-Path $root 'piper\piper.exe'
if (-not (Test-Path $exe)) {
  $zip = Join-Path $env:TEMP 'piper_windows_amd64.zip'
  Invoke-WebRequest 'https://github.com/rhasspy/piper/releases/download/2023.11.14-2/piper_windows_amd64.zip' -OutFile $zip
  Expand-Archive $zip -DestinationPath $root -Force
  Remove-Item $zip
}

foreach ($voice in $Voices) {
  # en_US-joe-medium -> en/en_US/joe/medium/
  $lang, $name, $quality = $voice -split '-', 3
  $base = "https://huggingface.co/rhasspy/piper-voices/resolve/main/$($lang.Split('_')[0])/$lang/$name/$quality/$voice"
  foreach ($ext in '.onnx', '.onnx.json') {
    $file = Join-Path $root "voices\$voice$ext"
    if (-not (Test-Path $file)) { Invoke-WebRequest "$base$ext" -OutFile $file }
  }
  Write-Output "voice ready: $voice"
}
Write-Output "Piper ready: $exe"
