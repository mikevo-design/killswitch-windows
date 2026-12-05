$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$reference = [xml](Get-Content 'src/locales/en.xml' -Raw)
$expected = @($reference.strings.s.key | Sort-Object)
$count=0
foreach ($file in Get-ChildItem 'src/locales/*.xml') {
    $locale = [xml](Get-Content $file.FullName -Raw)
    $keys = @($locale.strings.s.key | Sort-Object)
    if (($keys -join '|') -ne ($expected -join '|')) { throw "Missing, extra or duplicate keys: $($file.Name)" }
    foreach ($entry in $locale.strings.s) {
        if ([string]::IsNullOrWhiteSpace($entry.InnerText)) { throw "Empty translation: $($entry.key)" }
        $original = @($reference.strings.s | Where-Object key -eq $entry.key)[0].InnerText
        $a = @([regex]::Matches($original, '\{\d+\}') | ForEach-Object Value | Sort-Object)
        $b = @([regex]::Matches($entry.InnerText, '\{\d+\}') | ForEach-Object Value | Sort-Object)
        if (($a -join ',') -ne ($b -join ',')) { throw "Placeholder mismatch: $($file.Name)/$($entry.key)" }
        $count++
    }
}
Write-Output "PASS: $count translations checked for complete keys and matching placeholders."
