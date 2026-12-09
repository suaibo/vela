# Generate a frozen name-correction cue using installed Windows voices.
[CmdletBinding()]
param(
    [ValidateSet('en', 'zh')]
    [string]$Language = 'zh',
    [ValidateSet('cue', 'selection', 'correction')]
    [string]$Stage = 'cue',
    [switch]$Raw
)

$ErrorActionPreference = 'Stop'
$languageId = @{ en = '409'; zh = '804' }[$Language]
$cases = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot 'clarification_cases.json') | ConvertFrom-Json
$caseName = @{ en = 'en-confirm'; zh = 'cn-confirm' }[$Language]
$case = $cases | Where-Object { $_[0] -eq $caseName }
if ($null -eq $case) { throw "Missing frozen cue: $caseName" }

$roots = @('HKLM:\SOFTWARE\Microsoft\Speech_OneCore\Voices\Tokens', 'HKLM:\SOFTWARE\Microsoft\Speech\Voices\Tokens')
$voiceKey = foreach ($root in $roots) {
    if (Test-Path -LiteralPath $root) {
        Get-ChildItem -LiteralPath $root | Where-Object {
            $attributes = Get-ItemProperty -LiteralPath (Join-Path $_.PSPath 'Attributes') -ErrorAction SilentlyContinue
            ($attributes.Language -split ';') -contains $languageId
        }
    }
}
$chosen = $voiceKey | Select-Object -First 1
if ($null -eq $chosen) { throw "No installed Windows voice for $Language" }

$token = New-Object -ComObject SAPI.SpObjectToken
$token.SetId($chosen.Name, '', $false)
$voice = New-Object -ComObject SAPI.SpVoice
$voice.Voice = $token
$buffer = New-Object -ComObject SAPI.SpMemoryStream
$format = New-Object -ComObject SAPI.SpAudioFormat
$format.Type = 18  # SAFT16kHz16BitMono
$buffer.Format = $format
$voice.AllowAudioOutputFormatChangesOnNextSet = $false
$voice.AudioOutputStream = $buffer
$text = switch ($Stage) {
    'cue' { $case[1] }
    'selection' { $case[2][0] }
    'correction' { $case[2][1] }
}
$null = $voice.Speak($text, 0)
$pcm = [byte[]]$buffer.GetData()
$wave = $buffer.Format.GetWaveFormatEx()
if ($wave.SamplesPerSec -ne 16000 -or $wave.BitsPerSample -ne 16 -or $wave.Channels -ne 1 -or
    $pcm.Length -lt 2 -or $pcm.Length % 2 -ne 0) {
    throw 'Unexpected PCM format or length'
}
$peak = 0
for ($i = 0; $i -lt $pcm.Length; $i += 2) {
    $peak = [Math]::Max($peak, [Math]::Abs([int][BitConverter]::ToInt16($pcm, $i)))
}
if ($peak -eq 0) { throw 'The synthesized cue is silent' }

if ($Raw) {
    $stdout = [Console]::OpenStandardOutput()
    $stdout.Write($pcm, 0, $pcm.Length)
    $stdout.Flush()
} else {
    [pscustomobject]@{ case = $caseName; stage = $Stage; bytes = $pcm.Length; rate = $wave.SamplesPerSec; bits = $wave.BitsPerSample; channels = $wave.Channels; peak = $peak } | ConvertTo-Json -Compress
}
