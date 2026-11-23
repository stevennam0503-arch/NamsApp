<#
  Usage (run from the project folder):

    .\tools\generate_readme_all.ps1                 # ReadmeCore + ReadmeUI : split overview bundles under chat token limit
    .\tools\generate_readme_all.ps1 -Lite           # ReadmeAllLite         : full source bundle (including tests and l10n)
    .\tools\generate_readme_all.ps1 -Index          # ReadmeIndex           : small auto-generated project map
    .\tools\generate_readme_all.ps1 -Changed        # ReadmeChanged         : only changed files + git diff
    .\tools\generate_readme_all.ps1 -Files "lib/data/*.dart","test/data/player_manager_state_test.dart"
                                                    # ReadmeFiles           : exactly the files you list
#>
param(
  [switch]$Lite,
  [switch]$Index,
  [switch]$Changed,
  [string[]]$Files
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $root

$textExtensions = @(
  '.arb', '.bat', '.dart', '.gradle', '.java', '.json', '.kt', '.kts',
  '.lock', '.md', '.pro', '.properties', '.ps1', '.xml', '.yaml', '.yml'
)
$excludedDirectories = @(
  '.dart_tool', '.gradle', '.idea', '.pub', 'build', 'coverage', 'node_modules'
)
# Generated or logic-free files: not needed for AI review.
$noisePatterns = @(
  '^pubspec\.lock$',
  '^lib/l10n/app_localizations.*\.dart$',
  '^android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant\.java$',
  '^android/gradlew\.bat$',
  '^android/app/src/main/res/',
  '^\.metadata$',
  '^android/app/proguard-rules\.pro$'
)
# Extra exclusions for general AI architectural overview (ReadmeCore / ReadmeUI).
$overviewExcludePatterns = @(
  '^test/',
  '^lib/l10n/.*\.arb$',
  '^android/app/src/(debug|profile)/AndroidManifest\.xml$',
  '^android/gradle/wrapper/',
  '^android/\.gitignore$'
)
$skipNames = @(
  'ReadmeAll', 'ReadmeAllLite', 'ReadmeCore', 'ReadmeUI',
  'ReadmeIndex', 'ReadmeChanged', 'ReadmeFiles', 'local.properties'
)

function Get-RelativePath([System.IO.FileInfo]$file) {
  $file.FullName.Substring($root.Length + 1).Replace('\', '/')
}

function Test-IsNoise([string]$relativePath) {
  foreach ($pattern in $noisePatterns) {
    if ($relativePath -match $pattern) { return $true }
  }
  return $false
}

function Get-TextSourceFiles([string]$directory) {
  foreach ($file in Get-ChildItem -LiteralPath $directory -File) {
    if (($textExtensions -contains $file.Extension -or
         $file.Name -in @('.gitignore', '.metadata')) -and
        $file.Name -notin $skipNames) { $file }
  }
  foreach ($child in Get-ChildItem -LiteralPath $directory -Directory) {
    if ($excludedDirectories -notcontains $child.Name) {
      Get-TextSourceFiles $child.FullName
    }
  }
}

$allFiles = @(
  Get-ChildItem -LiteralPath $root -File |
    Where-Object {
      ($textExtensions -contains $_.Extension -or
       $_.Name -in @('.gitignore', '.metadata')) -and
      $_.Name -notin $skipNames
    }
  foreach ($directory in @('.github', 'android', 'lib', 'test', 'tools')) {
    $path = Join-Path $root $directory
    if (Test-Path -LiteralPath $path) { Get-TextSourceFiles $path }
  }
) | Sort-Object FullName -Unique

$keptFiles = @($allFiles | Where-Object { -not (Test-IsNoise (Get-RelativePath $_)) })

function Get-CodeLanguage([System.IO.FileInfo]$file) {
  if ($file.Name -eq '.gitignore') { return 'gitignore' }
  if ($file.Name -eq '.metadata') { return 'yaml' }
  switch ($file.Extension.ToLowerInvariant()) {
    '.arb' { 'json' }
    '.bat' { 'bat' }
    '.dart' { 'dart' }
    '.gradle' { 'groovy' }
    '.java' { 'java' }
    '.json' { 'json' }
    '.kt' { 'kotlin' }
    '.kts' { 'kotlin' }
    '.lock' { 'text' }
    '.md' { 'markdown' }
    '.pro' { 'proguard' }
    '.properties' { 'properties' }
    '.ps1' { 'powershell' }
    '.xml' { 'xml' }
    '.yaml' { 'yaml' }
    '.yml' { 'yaml' }
    default { 'text' }
  }
}

function Add-FileSections($sections, $files) {
  $fenceChar = [string][char]96
  foreach ($file in $files) {
    $relativePath = Get-RelativePath $file
    $content = [System.IO.File]::ReadAllText($file.FullName).TrimEnd("`r", "`n")
    $runs = [regex]::Matches($content, '`{3,}') | ForEach-Object Length
    $fenceLength = [Math]::Max(3, (($runs | Measure-Object -Maximum).Maximum + 1))
    $fence = $fenceChar * $fenceLength
    $language = Get-CodeLanguage $file
    $sections.Add(('## File: `{0}`' -f $relativePath))
    $sections.Add("$fence$language`n$content`n$fence")
  }
}

function Write-Output-File([string]$name, $sections) {
  $encoding = [System.Text.UTF8Encoding]::new($false)
  [System.IO.File]::WriteAllText(
    (Join-Path $root $name),
    (($sections -join "`n`n") + "`n"),
    $encoding
  )
}

function Get-DartSymbols([string]$text) {
  $names = [System.Collections.Generic.List[string]]::new()
  $typePattern = '(?m)^(?:(?:abstract|final|base|sealed|interface)\s+)*(class|enum|mixin|extension)\s+(\w+)'
  foreach ($m in [regex]::Matches($text, $typePattern)) {
    $names.Add("$($m.Groups[1].Value) $($m.Groups[2].Value)")
  }
  # Class members (0-2 spaces of indentation): methods, getters, setters.
  $memberPattern = '(?m)^ {0,2}(?:static\s+)?[\w<>?,.() ]+?\s+(?:get\s+|set\s+)?(_?[a-z]\w*)\s*[({]'
  foreach ($m in [regex]::Matches($text, $memberPattern)) {
    $name = $m.Groups[1].Value
    $ignored = @('if', 'for', 'while', 'switch', 'return', 'catch', 'try', 'async',
      'await', 'unawaited', 'final', 'pow', 'min', 'max', 'action', 'super', 'assert',
      'scheduleMicrotask', 'runApp', 'setState', 'setSheetState', 'notifyListeners')
    if ($name -notin $ignored -and
        -not $names.Contains($name)) {
      $names.Add($name)
    }
  }
  return $names
}

# ---------------------------------------------------------------- Index
if ($Index) {
  $sections = [System.Collections.Generic.List[string]]::new()
  $sections.Add('# ReadmeIndex - NamsApp project map')
  $sections.Add('Auto-generated map: each file with its line count and main classes/functions. Used to pick which files to read.')
  foreach ($file in $keptFiles) {
    $relativePath = Get-RelativePath $file
    $text = [System.IO.File]::ReadAllText($file.FullName)
    $lineCount = ($text -split "`n").Count
    $line = "- ``$relativePath`` ($lineCount lines)"
    if ($file.Extension -eq '.dart' -and $relativePath -like 'lib/*') {
      $symbols = Get-DartSymbols $text
      if ($symbols.Count -gt 0) { $line += ': ' + ($symbols -join ', ') }
    }
    $sections.Add($line)
  }
  Write-Output-File 'ReadmeIndex' $sections
  Write-Output "Generated ReadmeIndex for $($keptFiles.Count) files."
  return
}

# -------------------------------------------------------------- Changed
if ($Changed) {
  $names = @(
    git diff --name-only HEAD
    git ls-files --others --exclude-standard
  ) | Where-Object { $_ } | Sort-Object -Unique
  $changedFiles = @($keptFiles | Where-Object { $names -contains (Get-RelativePath $_) })
  $sections = [System.Collections.Generic.List[string]]::new()
  $sections.Add('# ReadmeChanged - files changed since last commit')
  $sections.Add("Changed files: $($changedFiles.Count)")
  $excludeSpecs = @(
    ':(exclude)lib/l10n/app_localizations*.dart',
    ':(exclude)pubspec.lock',
    ':(exclude)Readme*'
  )
  $stat = (git diff HEAD --stat -- . @excludeSpecs) -join "`n"
  $diff = (git diff HEAD -- . @excludeSpecs) -join "`n"
  $sections.Add("## git diff --stat`n``````text`n$stat`n``````")
  $sections.Add("## git diff`n``````diff`n$diff`n``````")
  $sections.Add('# Full content of changed files')
  Add-FileSections $sections $changedFiles
  Write-Output-File 'ReadmeChanged' $sections
  Write-Output "Generated ReadmeChanged with $($changedFiles.Count) files."
  return
}

# ---------------------------------------------------------------- Files
if ($Files -and $Files.Count -gt 0) {
  $picked = @(
    foreach ($pattern in $Files) {
      $normalized = $pattern.Replace('\', '/')
      $allFiles | Where-Object { (Get-RelativePath $_) -like $normalized }
    }
  ) | Sort-Object FullName -Unique
  $sections = [System.Collections.Generic.List[string]]::new()
  $sections.Add('# ReadmeFiles - selected files')
  $sections.Add("Included files: $($picked.Count)")
  Add-FileSections $sections $picked
  Write-Output-File 'ReadmeFiles' $sections
  Write-Output "Generated ReadmeFiles with $($picked.Count) files."
  return
}

# ------------------------------------------------------------ AllLite
if ($Lite) {
  $sections = [System.Collections.Generic.List[string]]::new()
  $sections.Add('# ReadmeAllLite - NamsApp full source bundle')
  $sections.Add('This file consolidates all kept project source and text configuration files (including tests and localization files). Each section identifies its original path relative to the project root.')
  $sections.Add("Included files: $($keptFiles.Count)")
  Add-FileSections $sections $keptFiles
  Write-Output-File 'ReadmeAllLite' $sections
  Write-Output "Generated ReadmeAllLite with $($keptFiles.Count) text files."
  return
}

# ------------------------------------------------------- Core & UI Split
$overviewFiles = @(
  $keptFiles | Where-Object {
    $rel = Get-RelativePath $_
    $excluded = $false
    foreach ($pattern in $overviewExcludePatterns) {
      if ($rel -match $pattern) {
        $excluded = $true
        break
      }
    }
    -not $excluded
  }
)

$coreFiles = @($overviewFiles | Where-Object { (Get-RelativePath $_) -notmatch '^lib/presentation/' })
$uiFiles   = @($overviewFiles | Where-Object { (Get-RelativePath $_) -match '^lib/presentation/' })

$coreSections = [System.Collections.Generic.List[string]]::new()
$coreSections.Add('# ReadmeCore - NamsApp core architecture & configuration')
$coreSections.Add('This file consolidates project configuration, native Android code, core utilities, data layer, domain logic, and app entry point (excluding lib/presentation, tests, and l10n).')
$coreSections.Add("Included files: $($coreFiles.Count)")
Add-FileSections $coreSections $coreFiles
Write-Output-File 'ReadmeCore' $coreSections

$uiSections = [System.Collections.Generic.List[string]]::new()
$uiSections.Add('# ReadmeUI - NamsApp presentation & widgets')
$uiSections.Add('This file consolidates all UI screens, controllers, and widgets under lib/presentation/.')
$uiSections.Add("Included files: $($uiFiles.Count)")
Add-FileSections $uiSections $uiFiles
Write-Output-File 'ReadmeUI' $uiSections

Write-Output "Generated ReadmeCore ($($coreFiles.Count) files) and ReadmeUI ($($uiFiles.Count) files)."