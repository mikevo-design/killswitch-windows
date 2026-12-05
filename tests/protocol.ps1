param([string]$Action, [string]$ServerIp)
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
if ($Action -eq 'Off') {
    Write-Output 'ERROR=Проверка ошибки: защита не изменена'
    exit 1
}
Write-Output 'STATE=ON'
Write-Output ('IP=' + $ServerIp)
Write-Output 'TUNNEL=Тестовый VPN'
Write-Output ('ADAPTERS=Action:' + $Action + ';ServerIp:' + $ServerIp + ';Bound:' + ($PSBoundParameters.Keys -join ',') + ';Args:' + ($args -join ','))
exit 0
