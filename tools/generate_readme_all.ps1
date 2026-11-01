$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$textExtensions = @(
  '.arb', '.bat', '.dart', '.gradle', '.java', '.json', '.kt', '.kts',
  '.lock', '.md', '.pro', '.properties', '.ps1', '.xml', '.yaml', '.yml'
)
$excludedDirectories = @(
  '.dart_tool', '.gradle', '.idea', '.pub', 'build', 'coverage', 'node_modules'
)

function Get-TextSourceFiles([string]$directory) {
  foreach ($file in Get-ChildItem -LiteralPath $directory -File) {
    if ($textExtensions -contains $file.Extension -or
        $file.Name -in @('.gitignore', '.metadata')) {
      if ($file.Name -ne 'local.properties') { $file }
    }
  }
  foreach ($child in Get-ChildItem -LiteralPath $directory -Directory) {
    if ($excludedDirectories -notcontains $child.Name) {
      Get-TextSourceFiles $child.FullName
    }
  }
}

$files = @(
  Get-ChildItem -LiteralPath $root -File |
    Where-Object {
      ($textExtensions -contains $_.Extension -or
       $_.Name -in @('.gitignore', '.metadata')) -and
      $_.Name -notin @('ReadmeAll', 'local.properties')
    }
  foreach ($directory in @('.github', 'android', 'lib', 'test', 'tools')) {
    Get-TextSourceFiles (Join-Path $root $directory)
  }
) | Sort-Object FullName -Unique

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

$sections = [System.Collections.Generic.List[string]]::new()
$sections.Add('# ReadmeAll - NamsApp source bundle')
$sections.Add('This file consolidates the current project source and text configuration for AI-assisted review. Each section identifies its original path relative to the project root. Binary assets, APKs, build output, dependency caches, IDE files, and machine-specific configuration are intentionally omitted.')
$sections.Add('For phone installation and testing, copy the separately built `nam.apk` from the project root to an Android device and open it to install. The APK is signed with the local Android debug keystore for development/testing, not public release. Library scans query all accessible Android MediaStore external storage volumes.')
$sections.Add("Included files: $($files.Count)")

$fenceChar = [string][char]96
foreach ($file in $files) {
  $relativePath = $file.FullName.Substring($root.Length + 1).Replace('\', '/')
  $content = [System.IO.File]::ReadAllText($file.FullName).TrimEnd("`r", "`n")
  $runs = [regex]::Matches($content, '`{3,}') | ForEach-Object Length
  $fenceLength = [Math]::Max(3, (($runs | Measure-Object -Maximum).Maximum + 1))
  $fence = $fenceChar * $fenceLength
  $language = Get-CodeLanguage $file
  $sections.Add(('## File: `{0}`' -f $relativePath))
  $sections.Add("$fence$language`n$content`n$fence")
}

$encoding = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText(
  (Join-Path $root 'ReadmeAll'),
  (($sections -join "`n`n") + "`n"),
  $encoding
)
Write-Output "Generated ReadmeAll with $($files.Count) text files."