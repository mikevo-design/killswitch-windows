$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$tokens = $null; $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src/killswitch.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
# Load function definitions only: never execute the firewall entry point.
foreach ($node in $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
    . ([scriptblock]::Create($node.Extent.Text))
}
$Group = 'VPN-KillSwitch'
$Dir = Join-Path $root 'output/test-state'
$IpFile = Join-Path $Dir 'server-ip.txt'
New-Item -ItemType Directory -Force $Dir | Out-Null
$script:checks = 0
function Assert($condition, $message) {
    if (-not $condition) { throw "FAIL: $message" }
    $script:checks++
}
function IsBlocked($ip, $ranges) {
    $n = ToNum $ip
    foreach ($range in $ranges) { $ends = $range.Split('-'); if ($n -ge (ToNum $ends[0]) -and $n -le (ToNum $ends[1])) { return $true } }
    return $false
}
foreach ($ip in @('0.0.0.0','1.2.3.4','255.255.255.255','192.168.1.10')) { Assert ((ToIp (ToNum $ip)) -eq $ip) "IPv4 round trip: $ip" }
foreach ($ip in @('1.2.3','1.2.3.256','01.2.3.4','x','1.2.3.4/24','1.2.3.-1')) { Assert (-not (Test-Ip $ip)) "Reject $ip" }
foreach ($servers in @(@('1.2.3.4'),@('0.0.0.0','255.255.255.255'),@('8.8.8.8','8.8.8.9','8.8.8.8','10.0.0.1'))) {
    $ranges = @(Get-BlockRanges $servers)
    foreach ($ip in $servers) { Assert (-not (IsBlocked $ip $ranges)) "Server must remain reachable: $ip" }
    foreach ($ip in @('10.0.0.2','172.16.0.1','192.168.1.1','169.254.1.1','224.0.0.1','255.255.255.255')) { Assert (-not (IsBlocked $ip $ranges)) "Local exception $ip" }
    foreach ($ip in @('9.9.9.9','172.15.255.255','172.32.0.0','192.169.0.1','240.0.0.1')) { Assert (IsBlocked $ip $ranges) "Public/reserved traffic must be blocked: $ip" }
}
# Firewall cmdlets below are mocks. A mutation log verifies ordering and rollback.
$script:adapters = @([pscustomobject]@{Name='Ethernet';InterfaceDescription='Intel';Status='Up'},[pscustomobject]@{Name='Wi-Fi';InterfaceDescription='Wireless';Status='Disabled'},[pscustomobject]@{Name='AmneziaWG';InterfaceDescription='WireGuard';Status='Up'})
function Get-NetAdapter { $script:adapters }
$script:rules = @(); $script:events = @(); $script:failAt = -1; $script:createCount = 0
function Get-NetFirewallRule { param($PolicyStore) $script:rules }
function New-NetFirewallRule {
    param($Name,$DisplayName,$Group,$Direction,$Profile,$Action,$InterfaceAlias,$RemoteAddress='Any',$Protocol='Any',$RemotePort='Any')
    $script:createCount++
    if ($script:createCount -eq $script:failAt) { throw 'Injected create failure' }
    $script:events += "create:$Name"
    $script:rules += [pscustomobject]@{Name=$Name;Group=$Group;Enabled='True';Direction=$Direction;Profile=$Profile;Action=$Action;Alias=$InterfaceAlias;Addresses=$RemoteAddress;Protocol=$Protocol;RemotePort=$RemotePort;Program='Any'}
}
function Remove-NetFirewallRule {
    param([Parameter(ValueFromPipeline)]$InputObject,$Name,$Group)
    process {
        if ($InputObject) { $Name = $InputObject.Name }
        $script:events += "remove:$Name"
        $script:rules = @($script:rules | Where-Object { if ($Group) { $_.Group -ne $Group } else { $_.Name -ne $Name } })
    }
}
$script:profileEnabled = 'True'
function Get-NetFirewallProfile { [pscustomobject]@{Enabled=$script:profileEnabled} }
function Set-NetFirewallProfile { param([switch]$All,$Enabled) $script:events += 'profile' }
function Get-NetFirewallInterfaceFilter { param([Parameter(ValueFromPipeline)]$r) process { [pscustomobject]@{InterfaceAlias=$r.Alias} } }
function Get-NetFirewallAddressFilter { param([Parameter(ValueFromPipeline)]$r) process { [pscustomobject]@{RemoteAddress=$r.Addresses;LocalAddress='Any'} } }
function Get-NetFirewallPortFilter { param([Parameter(ValueFromPipeline)]$r) process { [pscustomobject]@{Protocol=$r.Protocol;RemotePort=$r.RemotePort;LocalPort='Any'} } }
function Get-NetFirewallApplicationFilter { param([Parameter(ValueFromPipeline)]$r) process { [pscustomobject]@{Program=$r.Program} } }
function Get-NetFirewallServiceFilter { param([Parameter(ValueFromPipeline)]$r) process { [pscustomobject]@{Service='Any'} } }
function Get-NetFirewallInterfaceTypeFilter { param([Parameter(ValueFromPipeline)]$r) process { [pscustomobject]@{InterfaceType='Any'} } }
Enable-Switch '203.0.113.42'
Assert ($script:rules.Count -eq 6) 'Include disabled Wi-Fi, exclude VPN'
Assert ((Report) -contains 'STATE=ON') 'Complete effective policy is ON'
$script:rules[0].Enabled = 'False'
Assert ((Report) -contains 'STATE=DEGRADED') 'Disabled rule is not protected'
$script:rules[0].Enabled = 'True'
$script:rules[0].Program = 'some.exe'
Assert ((Report) -contains 'STATE=DEGRADED') 'Application-scoped block cannot claim protection'
$script:rules[0].Program = 'Any'
$script:profileEnabled = 'False'
Assert ((Report) -contains 'STATE=DEGRADED') 'Disabled firewall is not protected'
$script:profileEnabled = 'True'
$script:adapters += [pscustomobject]@{Name='USB Ethernet';InterfaceDescription='USB';Status='Up'}
Assert ((Report) -contains 'STATE=DEGRADED') 'New adapter detected as uncovered'
$script:adapters = $script:adapters[0..2]
$oldNames = @($script:rules.Name)
$oldIp = [IO.File]::ReadAllText($IpFile)
$script:createCount = 0; $script:failAt = 2
try { Enable-Switch '203.0.113.43'; throw 'Expected injected failure' } catch { Assert ($_.Exception.Message -eq 'Injected create failure') 'Injected failure propagates' }
Assert (($script:rules.Name -join ',') -eq ($oldNames -join ',')) 'Failed update preserves old rules'
Assert ([IO.File]::ReadAllText($IpFile) -eq $oldIp) 'Failed update preserves saved IP'
$script:failAt = -1; $script:events = @(); $script:createCount = 0
Enable-Switch '203.0.113.43'
$firstRemove = -1; $lastCreate = -1
for ($i=0; $i -lt $script:events.Count; $i++) {
    if ($script:events[$i] -like 'create:*') { $lastCreate=$i }
    if ($firstRemove -lt 0 -and $script:events[$i] -like 'remove:*') { $firstRemove=$i }
}
Assert ($firstRemove -gt $lastCreate) 'All replacement rules precede old-rule removal'
Assert ((Report) -contains 'STATE=ON') 'Successful replacement remains protected'
Disable-Switch
Assert ((Report) -contains 'STATE=OFF') 'Disable clears managed rules'
$vpnGuid = [guid]::NewGuid().ToString()
foreach ($adapter in $script:adapters) { $adapter | Add-Member NoteProperty InterfaceGuid ([guid]::NewGuid().ToString()) -Force }
$script:adapters[2].InterfaceGuid = $vpnGuid
$TrustedGuid = $vpnGuid
Assert ((Get-TunnelNames) -contains 'AmneziaWG') 'Explicit GUID selects adapter'
$script:adapters[2].Name = 'Renamed tunnel'
Assert ((Get-TunnelNames) -contains 'Renamed tunnel') 'Rename preserves explicit trust'
$script:adapters[0].InterfaceDescription = 'WireGuard alternative'
Assert ((Get-LeakAdapterNames) -contains 'Ethernet') 'Other VPN-like name is not implicitly trusted'
$script:adapters[2].InterfaceGuid = [guid]::NewGuid().ToString()
Assert (@(Get-TunnelNames).Count -eq 0) 'Recreated GUID is not silently trusted'
Assert ((Get-LeakAdapterNames) -contains 'Renamed tunnel') 'Recreated tunnel is included in block candidates'
$TrustedGuid = ''
$script:adapters += [pscustomobject]@{Name='ghost-tap';InterfaceDescription='TAP-Windows';Status='Not Present';InterfaceGuid=[guid]::NewGuid().ToString()}
Assert (@(Get-PresentAdapters | Where-Object Name -eq 'ghost-tap').Count -eq 0) 'Removed adapter is not passed to firewall'
Assert (@(Get-PresentAdapters | Where-Object Name -eq 'Wi-Fi').Count -eq 1) 'Disabled adapter remains managed'
$TrustedGuid = $vpnGuid
Enable-Switch '203.0.113.43'
Assert (@($script:rules | Where-Object Alias -eq 'ghost-tap').Count -eq 0) 'No firewall rules created for Not Present adapter'
Assert ((Report) -contains 'STATE=ON') 'Absent ghost adapter does not cause false incomplete coverage'
$TrustedGuid = ''
Write-Output "PASS: $script:checks checks; no real firewall cmdlets executed."
