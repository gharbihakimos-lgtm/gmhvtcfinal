param(
  [Parameter(Mandatory = $true, Position = 0)]
  [ValidateSet('client', 'chauffeur')]
  [string]$Application,
  [Parameter(Position = 1)]
  [string]$Action = 'run',
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$FlutterArguments
)

$config = Join-Path $PSScriptRoot 'carto.local.json'
if (-not (Test-Path -LiteralPath $config)) { throw 'Configuration CARTO absente.' }
$project = if ($Application -eq 'client') { 'gmh_vtc_app' } else { 'gmh_vtc_driver' }
Push-Location (Join-Path $PSScriptRoot $project)
try {
  if ($Action -eq 'build') {
    if (-not $FlutterArguments -or $FlutterArguments.Count -lt 1) {
      throw 'Précisez la cible, par exemple appbundle.'
    }
    $target = $FlutterArguments[0]
    $rest = @($FlutterArguments | Select-Object -Skip 1)
    & flutter build $target "--dart-define-from-file=$config" @rest
  } else {
    & flutter $Action "--dart-define-from-file=$config" @FlutterArguments
  }
  exit $LASTEXITCODE
} finally {
  Pop-Location
}
