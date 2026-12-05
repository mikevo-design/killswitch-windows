# Engine for the Kill Switch app. The exe embeds this file.
# Adapter-based protection for recognized TUN VPN clients; proxy-only clients are not supported.
# Only the VPN server IP and the local network stay reachable on other adapters.
param(
    [ValidateSet("Status", "On", "Off")]
    [string]$Action = "Status",
    [string]$ServerIp = "",
    [string]$TrustedGuid = ""
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$WarningPreference = "SilentlyContinue"
$VerbosePreference = "SilentlyContinue"
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
$OutputEncoding = [Console]::OutputEncoding

$Group = "VPN-KillSwitch"
$Dir = Join-Path $env:ProgramData "VPN-KillSwitch"
$IpFile = Join-Path $Dir "server-ip.txt"

function Emit([string]$key, [string]$value) {
    if ($null -eq $value) { $value = "" }
    Write-Output ($key + "=" + ($value -replace "[\r\n]", " "))
}

function Test-Ip([string]$s) {
    if ([string]::IsNullOrWhiteSpace($s)) { return $false }
    $parts = $s.Trim().Split(".")
    if ($parts.Count -ne 4) { return $false }
    foreach ($part in $parts) {
        $n = 0
        if (-not [int]::TryParse($part, [ref]$n)) { return $false }
        if ($part -ne "$n") { return $false }
        if ($n -lt 0 -or $n -gt 255) { return $false }
    }
    return $true
}

function ToNum([string]$ip) {
    $b = ([System.Net.IPAddress]::Parse($ip)).GetAddressBytes()
    [uint64]$b[0] * 16777216 + [uint64]$b[1] * 65536 + [uint64]$b[2] * 256 + [uint64]$b[3]
}

function ToIp([uint64]$n) {
    # Do not use -f here: "%" and the comma bind tighter and drop the other octets.
    $a = [math]::Floor($n / 16777216)
    $b = [math]::Floor($n / 65536) % 256
    $c = [math]::Floor($n / 256) % 256
    $d = $n % 256
    "$a.$b.$c.$d"
}

function Cidr([string]$c) {
    $p = $c.Split("/")
    $s = ToNum $p[0]
    $size = [uint64][math]::Pow(2, 32 - [int]$p[1])
    ,@($s, ($s + $size - 1))
}

function Get-SavedIps {
    $list = New-Object System.Collections.Generic.List[string]
    if (Test-Path $IpFile) {
        foreach ($line in @(Get-Content $IpFile)) {
            $t = $line.Trim()
            if (Test-Ip $t) { [void]$list.Add($t) }
        }
    }
    return $list.ToArray()
}

function Get-RequestedIps([string]$raw) {
    $list = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($raw)) {
        foreach ($ip in @(Get-SavedIps)) { [void]$list.Add($ip) }
        if ($list.Count -eq 0) { throw "KS:needIp" }
        return $list.ToArray()
    }
    foreach ($part in ($raw -split "[,\s;]+")) {
        $t = $part.Trim()
        if ($t -eq "") { continue }
        if (-not (Test-Ip $t)) { throw "KS:invalidIp:$t" }
        [void]$list.Add($t)
    }
    if ($list.Count -eq 0) { throw "KS:needIp" }
    return $list.ToArray()
}

function Get-BlockRanges([string[]]$ips) {
    $allow = @()
    foreach ($ip in $ips) {
        $n = ToNum $ip
        $allow += ,@($n, $n)
    }
    foreach ($c in @("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "224.0.0.0/4", "255.255.255.255/32")) {
        $allow += ,(Cidr $c)
    }
    $allow = @($allow | Sort-Object { $_[0] })

    $block = New-Object System.Collections.Generic.List[string]
    [uint64]$cur = 0
    $max = [uint64]4294967295
    foreach ($r in $allow) {
        if ($r[0] -gt $cur) { [void]$block.Add((ToIp $cur) + "-" + (ToIp ($r[0] - 1))) }
        if (($r[1] + 1) -gt $cur) { $cur = $r[1] + 1 }
    }
    if ($cur -le $max) { [void]$block.Add((ToIp $cur) + "-" + (ToIp $max)) }

    foreach ($ip in $ips) {
        $t = ToNum $ip
        foreach ($range in $block) {
            $parts = $range.Split("-")
            if (($t -ge (ToNum $parts[0])) -and ($t -le (ToNum $parts[1]))) {
                throw "KS:rangeError"
            }
        }
    }
    return $block.ToArray()
}

function Get-PresentAdapters {
    @(Get-NetAdapter -ErrorAction Stop | Where-Object {
        $_.Name -and $_.Status -notin @('Not Present', 'NotPresent')
    })
}

function Test-TunnelAdapter($adapter) {
    $text = ([string]$adapter.InterfaceDescription) + " " + ([string]$adapter.Name)
    if ($text -match '(?i)wireguard|wintun|tap-windows|tap-win32|openvpn|amnezia|nordlynx|tun2socks|softether|anyconnect|fortinet|globalprotect|protonvpn|mullvad|tailscale|zerotier|sing-box|singbox|xray|v2ray|hiddify|nekobox|nekoray|mihomo|hysteria|outline') { return $true }
    if ($text -match '(?i)\bhapp\b') { return $true }
    if ($text -match '(?i)\btun\d*\b') { return $true }
    return $false
}

function Get-TunnelNames {
    @(Get-PresentAdapters | Where-Object {
        if ($TrustedGuid) { $_.HardwareInterface -ne $true -and ([string]$_.InterfaceGuid).Trim('{}') -eq $TrustedGuid.Trim('{}') }
        else { Test-TunnelAdapter $_ }
    } | ForEach-Object { $_.Name })
}

function Get-LeakAdapterNames {
    $tunnels = @(Get-TunnelNames)
    @(Get-PresentAdapters | Where-Object {
        $_.Name -and ($tunnels -notcontains $_.Name)
    } | ForEach-Object { $_.Name })
}

function Get-IPv6BlockRanges {
    @("::-fe7f:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "fec0::-feff:ffff:ffff:ffff:ffff:ffff:ffff:ffff")
}

function Normalize-Addresses($addresses) {
    @($addresses | ForEach-Object {
        # Windows may compress IPv6 addresses when returning a filter.
        (($_ -split '-') | ForEach-Object {
            $address = $null
            if ([System.Net.IPAddress]::TryParse($_, [ref]$address)) { $address.ToString() } else { $_ }
        }) -join '-'
    } | Sort-Object -Unique) -join ','
}

function Test-Coverage($rules, $adapters, $ips) {
    if ($adapters.Count -eq 0 -or $ips.Count -eq 0) { return $false }
    $expected = Normalize-Addresses (@(Get-BlockRanges $ips) + @(Get-IPv6BlockRanges))
    foreach ($alias in $adapters) {
        $internet = $false; $udp = $false; $tcp = $false
        foreach ($rule in $rules) {
            if ($rule.Enabled -ne 'True' -or $rule.Direction -ne 'Outbound' -or $rule.Action -ne 'Block' -or $rule.Profile -ne 'Any') { continue }
            $interfaces = @($rule | Get-NetFirewallInterfaceFilter -ErrorAction Stop)
            if (@($interfaces.InterfaceAlias) -notcontains $alias) { continue }
            $address = $rule | Get-NetFirewallAddressFilter -ErrorAction Stop
            $port = $rule | Get-NetFirewallPortFilter -ErrorAction Stop
            $app = $rule | Get-NetFirewallApplicationFilter -ErrorAction Stop
            $service = $rule | Get-NetFirewallServiceFilter -ErrorAction Stop
            $type = $rule | Get-NetFirewallInterfaceTypeFilter -ErrorAction Stop
            if ($app.Program -ne 'Any' -or $service.Service -ne 'Any' -or $type.InterfaceType -ne 'Any' -or $address.LocalAddress -ne 'Any' -or $port.LocalPort -ne 'Any') { continue }
            if ($rule.Name -like 'KS2-*-internet' -and $port.Protocol -eq 'Any' -and $port.RemotePort -eq 'Any' -and (Normalize-Addresses $address.RemoteAddress) -eq $expected) { $internet = $true }
            if ((Normalize-Addresses $address.RemoteAddress) -eq 'Any' -and $port.RemotePort -eq '53') {
                if ($port.Protocol -in @('UDP', '17')) { $udp = $true }
                if ($port.Protocol -in @('TCP', '6')) { $tcp = $true }
            }
        }
        if (-not ($internet -and $udp -and $tcp)) { return $false }
    }
    return $true
}

function Report {
    # Read the effective policy, not just locally stored rule objects.
    $rules = @(Get-NetFirewallRule -PolicyStore ActiveStore -ErrorAction Stop | Where-Object Group -eq $Group)
    $ips = @(Get-SavedIps)
    $tunnels = @(Get-TunnelNames)
    $adapters = @(Get-LeakAdapterNames)
    $profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
    if ($rules.Count -eq 0) { Emit "STATE" "OFF" }
    elseif (@($profiles | Where-Object { $_.Enabled -ne 'True' }).Count -gt 0 -or -not (Test-Coverage $rules $adapters $ips)) { Emit "STATE" "DEGRADED" }
    else { Emit "STATE" "ON" }
    Emit "IP" ($ips -join ",")
    Emit "TUNNEL" ($tunnels -join "|")
    Emit "ADAPTERS" ($adapters -join "|")
    $all = @(Get-PresentAdapters)
    $selected = @($all | Where-Object { $TrustedGuid -and ([string]$_.InterfaceGuid).Trim('{}') -eq $TrustedGuid.Trim('{}') })
    $vpnState = 'UNSELECTED'
    if ($TrustedGuid) { $vpnState = if ($selected.Count -eq 0) { 'MISSING' } elseif ($selected[0].HardwareInterface -eq $true) { 'UNSUPPORTED' } elseif ($selected[0].Status -eq 'Up') { 'UP' } else { 'DOWN' } }
    Emit "VPNSTATE" $vpnState
    Emit "TRUSTEDGUID" $TrustedGuid
    Emit "CANDIDATES" ((@($all | Where-Object { $_.HardwareInterface -ne $true } | ForEach-Object {
        ([string]$_.InterfaceGuid).Trim('{}') + '~' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes([string]$_.Name)) + '~' + [string]$_.Status
    })) -join '|')
}

function Enable-Switch([string]$raw) {
    $ips = @(Get-RequestedIps $raw)
    $block = @(Get-BlockRanges $ips)
    $block6 = @(Get-IPv6BlockRanges)
    $tunnels = @(Get-TunnelNames)
    $adapters = @(Get-PresentAdapters | Where-Object {
        $_.Name -and ($tunnels -notcontains $_.Name)
    })
    if ($adapters.Count -eq 0) { throw "KS:noAdapters" }

    $existing = @(Get-NetFirewallRule -ErrorAction Stop | Where-Object Group -eq $Group)
    $generation = 'KS2-' + [guid]::NewGuid().ToString('N')
    $created = New-Object System.Collections.Generic.List[string]
    $committed = $false

    try {
        $c = @{ Group = $Group; Direction = "Outbound"; Profile = "Any"; Action = "Block"; ErrorAction = "Stop" }
        $index = 0
        foreach ($a in $adapters) {
            $prefix = "$generation-$index"
            $name = "$prefix-internet"
            [void]$created.Add($name)
            New-NetFirewallRule @c -Name $name -DisplayName "KS block internet on $($a.Name)" -InterfaceAlias $a.Name -RemoteAddress ($block + $block6) | Out-Null
            foreach ($proto in @("UDP", "TCP")) {
                $name = "$prefix-dns-$proto"
                [void]$created.Add($name)
                New-NetFirewallRule @c -Name $name -DisplayName "KS block DNS $proto on $($a.Name)" -InterfaceAlias $a.Name -Protocol $proto -RemotePort 53 | Out-Null
            }
            $index++
        }
        Set-NetFirewallProfile -All -Enabled True -ErrorAction Stop
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        $pending = Join-Path $Dir ($generation + '.tmp')
        Set-Content -LiteralPath $pending -Value $ips -Encoding ASCII
        Move-Item -LiteralPath $pending -Destination $IpFile -Force
        $committed = $true
        # Old and new blocks overlap until the replacement is fully installed.
        foreach ($rule in $existing) { $rule | Remove-NetFirewallRule -ErrorAction Stop }
    }
    catch {
        if (-not $committed) {
            foreach ($name in $created) { Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue }
        }
        throw
    }
}

function Disable-Switch {
    $existing = @(Get-NetFirewallRule -ErrorAction Stop | Where-Object Group -eq $Group)
    if ($existing.Count -gt 0) { Remove-NetFirewallRule -Group $Group }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and $Action -ne "Status") {
    Emit "ERROR" "KS:admin"
    exit 1
}

try {
    if ($Action -eq "On") { Enable-Switch $ServerIp }
    elseif ($Action -eq "Off") { Disable-Switch }
    Report
    exit 0
}
catch {
    Emit "ERROR" $_.Exception.Message
    try { Report } catch { }
    exit 1
}
