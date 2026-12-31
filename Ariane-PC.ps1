# Ariane sur ton PC. Ce programme demande à l'A13, sur ton Wi-Fi, quel bouton tu as touché.
# Il n'ouvre que ce qui est écrit dans boutons.txt, sur ce PC. L'A13 ne peut rien lancer d'autre.
param([string]$Mode = '')
$ErrorActionPreference = 'Stop'
$Dossier = if ($env:ARIANE_DOSSIER) { $env:ARIANE_DOSSIER } else { Join-Path $env:LOCALAPPDATA 'Ariane' }
$Lien = Join-Path $Dossier 'lien.txt'
$Liste = Join-Path $Dossier 'boutons.txt'
$Modele = @'
# Un bouton par ligne : Nom = ce qu'il ouvre (un site, une appli ou un dossier).
# Un espace ouvre plusieurs choses d'un coup : son nom entre crochets, puis une chose par ligne.
# Enregistre ce fichier : les boutons changent tout de suite sur l'A13.

Chrome = chrome.exe
Gmail = https://mail.google.com
Agenda = https://calendar.google.com
Claude = https://claude.ai
Téléchargements = shell:Downloads
Instagram = https://www.instagram.com
CapCut = https://www.capcut.com

[Candidatures de stage]
https://www.jobteaser.com
https://www.linkedin.com/jobs
https://drive.google.com
https://mail.google.com
'@

# --- les boutons ---
function Lire-Boutons {
    if (-not (Test-Path $Liste)) { [IO.File]::WriteAllText($Liste, $Modele, (New-Object Text.UTF8Encoding $true)) }
    $r = New-Object Collections.Specialized.OrderedDictionary; $espace = $null
    foreach ($l in [IO.File]::ReadAllLines($Liste, [Text.Encoding]::UTF8)) {
        $l = $l.Trim(); if (-not $l) { $espace = $null; continue }; if ($l.StartsWith('#')) { continue }
        if ($l -match '^\[(.+)\]$') { $espace = Couper $Matches[1]; $r[$espace] = @{ espace = $true; cibles = @() }; continue }
        if ($espace) { $r[$espace].cibles += $l; continue }
        $i = $l.IndexOf(' = '); if ($i -gt 0) { $r[(Couper $l.Substring(0, $i))] = @{ espace = $false; cibles = @($l.Substring($i + 3).Trim()) } }
    }
    return $r
}
function Couper([string]$t) { $t = ($t -replace '\s+', ' ').Trim(); if ($t.Length -gt 40) { $t.Substring(0, 40) } else { $t } }
function Ouvrir([string]$cible) { Start-Process -FilePath $cible }

# --- les touches ---
$Touches = @{ lecture = 0xB3; suivant = 0xB0; precedent = 0xB1; muet = 0xAD; moins = 0xAE; plus = 0xAF }
function Charger-Windows {
    if ('Ariane.Pc' -as [type]) { return }
    Add-Type -Namespace Ariane -Name Pc -MemberDefinition @'
[DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
[DllImport("user32.dll")] public static extern bool LockWorkStation();
[DllImport("kernel32.dll")] public static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
[StructLayout(LayoutKind.Sequential)] public struct Mem { public uint n; public uint load; public ulong total, free, a, b, c, d, e; }
[DllImport("kernel32.dll")] public static extern bool GlobalMemoryStatusEx(ref Mem m);
public static void Press(params byte[] k) { foreach (byte x in k) keybd_event(x, 0, 0, UIntPtr.Zero); for (int i = k.Length - 1; i >= 0; i--) keybd_event(k[i], 0, 2, UIntPtr.Zero); }
public static long[] Times() { long i, k, u; GetSystemTimes(out i, out k, out u); return new long[] { i, k + u }; }
public static ulong[] Memory() { Mem m = new Mem(); m.n = (uint)Marshal.SizeOf(typeof(Mem)); GlobalMemoryStatusEx(ref m); return new ulong[] { m.total - m.free, m.total }; }
'@
}
function Appuyer([byte[]]$t) { [Ariane.Pc]::Press($t) }
function Verrouiller { [void][Ariane.Pc]::LockWorkStation() }
function Faire([string]$ordre) {
    $k, $v = $ordre -split ':', 2
    if ($k -eq 'touche') {
        if ($Touches.ContainsKey($v)) { Appuyer @([byte]$Touches[$v]) }
        elseif ($v -eq 'bureau') { Appuyer @([byte]0x5B, [byte]0x44) }
        elseif ($v -eq 'capture') { Appuyer @([byte]0x5B, [byte]0x10, [byte]0x53) }
        elseif ($v -eq 'verrou') { Verrouiller }
    } elseif ($k -eq 'ouvre') {
        $b = Lire-Boutons; if ($v -and $b.Contains($v)) { foreach ($c in $b[$v].cibles) { try { Ouvrir $c } catch { Write-Host "Impossible d'ouvrir : $c" } } }
    }
}

# --- l'état du PC ---
$script:cpuAvant = $null; $script:netAvant = $null
function Temps-Cpu { [Ariane.Pc]::Times() }
function Memoire { [Ariane.Pc]::Memory() }
function Mesurer {
    $t = Temps-Cpu; $cpu = 0; if ($script:cpuAvant) { $d = $t[1] - $script:cpuAvant[1]; if ($d -gt 0) { $cpu = [Math]::Round(100 * (1 - ($t[0] - $script:cpuAvant[0]) / $d)) } }; $script:cpuAvant = $t
    $m = Memoire; $go = 1073741824
    $recu = 0L; $envoye = 0L; foreach ($n in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) { if ($n.OperationalStatus -eq 'Up' -and $n.NetworkInterfaceType -notin 'Loopback', 'Tunnel') { try { $s = $n.GetIPStatistics(); $recu += $s.BytesReceived; $envoye += $s.BytesSent } catch { } } }
    $h = [Diagnostics.Stopwatch]::GetTimestamp() / [Diagnostics.Stopwatch]::Frequency; $bas = 0; $haut = 0
    if ($script:netAvant) { $e = [Math]::Max(0.5, $h - $script:netAvant[2]); $bas = [Math]::Max(0, [Math]::Round(($recu - $script:netAvant[0]) / $e / 1024)); $haut = [Math]::Max(0, [Math]::Round(($envoye - $script:netAvant[1]) / $e / 1024)) }; $script:netAvant = @($recu, $envoye, $h)
    $racine = if ($env:SystemDrive) { $env:SystemDrive + '\' } else { '/' }; $d = New-Object IO.DriveInfo $racine
    return [ordered]@{ cpu = [Math]::Min(100, [Math]::Max(0, $cpu)); mem = [Math]::Round($m[0] / $go, 1); memt = [Math]::Round($m[1] / $go, 1); libre = [Math]::Round($d.AvailableFreeSpace / $go); disque = [Math]::Round($d.TotalSize / $go); bas = $bas; haut = $haut }
}

# --- Claude Code : compte ce qui est écrit dans ses journaux, sur ce PC. Rien du contenu n'est envoyé. ---
$script:lus = @{}; $script:reponses = @{}
function Suivre-Claude([string]$racine) {
    $now = [DateTime]::UtcNow; $actives = @(); $jour = [DateTime]::Today.ToUniversalTime(); $debut = $now.AddHours(-5); if ($jour -lt $debut) { $debut = $jour }
    if (Test-Path $racine) {
        foreach ($f in Get-ChildItem $racine -Recurse -Filter *.jsonl -File -ErrorAction SilentlyContinue) {
            if ($f.LastWriteTimeUtc -lt $debut) { continue }
            $sous = $f.FullName -match '[\\/]subagents[\\/]'
            if (-not $sous -and $f.LastWriteTimeUtc -gt $now.AddMinutes(-5)) { $actives += $f }
            $pos = 0L; if ($script:lus.ContainsKey($f.FullName)) { $pos = $script:lus[$f.FullName].pos }; if ($f.Length -lt $pos) { $pos = 0L }; if ($f.Length -eq $pos) { continue }
            $s = New-Object IO.FileStream($f.FullName, 'Open', 'Read', 'ReadWrite,Delete')
            try {
                [void]$s.Seek($pos, 'Begin'); $lect = New-Object IO.StreamReader($s, [Text.Encoding]::UTF8); $texte = $lect.ReadToEnd(); $fin = $texte.LastIndexOf("`n"); if ($fin -lt 0) { continue }
                $texte = $texte.Substring(0, $fin + 1); $projet = if ($script:lus.ContainsKey($f.FullName)) { $script:lus[$f.FullName].projet } else { '' }
                foreach ($l in $texte.Split("`n")) {
                    if (-not $projet -and $l -match '"cwd":"((?:[^"\\]|\\.)*)"') { $projet = ($Matches[1] -replace '\\\\', '\') -replace '^.*[\\/]', '' }
                    if ($l.IndexOf('"output_tokens"') -lt 0 -or $l -notmatch '"id":"(msg_[^"]+)"') { continue }; $id = $Matches[1]
                    $n = [regex]::Matches($l, '"output_tokens":(\d+)'); $h = [regex]::Matches($l, '"timestamp":"([^"]+)"'); if ($n.Count -eq 0 -or $h.Count -eq 0) { continue }
                    $quand = [DateTime]::Parse($h[$h.Count - 1].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture, 'AdjustToUniversal'); $v = [long]$n[0].Groups[1].Value
                    if (-not $script:reponses.ContainsKey($id) -or $script:reponses[$id][1] -lt $v) { $script:reponses[$id] = @($quand, $v) }
                }
                $script:lus[$f.FullName] = @{ pos = $pos + [Text.Encoding]::UTF8.GetByteCount($texte); projet = $projet }
            } finally { $s.Dispose() }
        }
    }
    foreach ($k in @($script:reponses.Keys)) { if ($script:reponses[$k][0] -lt $debut) { $script:reponses.Remove($k) } }
    $cinq = 0L; $auj = 0L; foreach ($r in $script:reponses.Values) { if ($r[0] -gt $now.AddHours(-5)) { $cinq += $r[1] }; if ($r[0] -ge $jour) { $auj += $r[1] } }
    $noms = @($actives | Sort-Object LastWriteTimeUtc -Descending | ForEach-Object { if ($script:lus.ContainsKey($_.FullName)) { $script:lus[$_.FullName].projet } } | Where-Object { $_ } | Select-Object -Unique -First 4)
    return @{ actives = $actives.Count; projets = ($noms -join ', '); cinq = $cinq; jour = $auj }
}

# --- les mises à jour : rien n'est remplacé sans la signature d'Ariane ---
$Version = 3
$Depot = 'https://raw.githubusercontent.com/Lilroums/ariane-app/main/'
$Cle = '<RSAKeyValue><Modulus>7SnKx6nP5z46Ns9EW0sbZ7EOj1BrVr3FEULBUpG77DXcAXs/+77tkTUwnWjWjeoRm2at0QnJAIsM6v4R9i9Q8J2wpQZB09+lTxpsRb7zpUU3UU3NBAJMTb0MrepeMmeOu3TB15gQg6uISXhbkzpd2QqZVQWfB/Ihbi618Bm1crXpx89L2FcJW3WA6JEwdf2M8yuRJ6hAqoAV2P7LgavcIiuiKkCAsgXWq3k5fuvpyR7ddIfJ8g5ZjBkPyYZRCGF/KNtR4FsO77WZXEe+fxTYaq3TtXnQQFifSGGw9gafa1f5Jrbp+yaymJrcUVTzX+p6Vu+H6CwuzY9l6HL7lV74JQ==</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'
function Prendre([string]$nom) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $q = [Net.HttpWebRequest]::Create($Depot + $nom); $q.Timeout = 15000; $q.ReadWriteTimeout = 15000; $r = $q.GetResponse()
    try { $m = New-Object IO.MemoryStream; $r.GetResponseStream().CopyTo($m); return ,$m.ToArray() } finally { $r.Close() }
}
function Signee([byte[]]$liste, [string]$signe) {
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider; $rsa.PersistKeyInCsp = $false
    try { $rsa.FromXmlString($Cle); return $rsa.VerifyData($liste, 'SHA256', [Convert]::FromBase64String($signe.Trim())) } catch { return $false } finally { $rsa.Dispose() }
}
function Mettre-A-Jour([string]$cible) {
    $t = Prendre 'pc.txt'; if (-not (Signee $t ([Text.Encoding]::ASCII.GetString((Prendre 'pc.txt.sig'))))) { return $false }
    $l = [Text.Encoding]::UTF8.GetString($t) -split "`r?`n"; if ($l.Count -lt 6 -or [int]$l[0] -le $Version -or $l[2] -notmatch '^[A-Za-z0-9._-]{1,60}$') { return $false }
    $f = Prendre $l[2]; $h = [Security.Cryptography.SHA256]::Create(); $e = ([BitConverter]::ToString($h.ComputeHash($f)) -replace '-', '').ToLower(); if ($e -ne $l[4]) { return $false }
    $tmp = $cible + '.nouveau'; [IO.File]::WriteAllBytes($tmp, $f); Move-Item $tmp $cible -Force; return $true
}

# L'extension « Ariane in Chrome » : le dossier est tenu à jour ici, Chrome la recharge seule.
$Extension = if ($env:ARIANE_CHROME) { $env:ARIANE_CHROME } else { Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Ariane in Chrome' }
function Tenir-Extension([string]$ou) {
    $marque = Join-Path $ou 'version.txt'; $ici = 0; if (Test-Path $marque) { $ici = [int]([IO.File]::ReadAllText($marque).Trim()) }
    $t = Prendre 'chrome.txt'; if (-not (Signee $t ([Text.Encoding]::ASCII.GetString((Prendre 'chrome.txt.sig'))))) { return $false }
    $l = [Text.Encoding]::UTF8.GetString($t) -split "`r?`n"; if ($l.Count -lt 6 -or [int]$l[0] -le $ici -or $l[2] -notmatch '^[A-Za-z0-9._-]{1,60}$') { return $false }
    $f = Prendre $l[2]; $h = [Security.Cryptography.SHA256]::Create(); if (([BitConverter]::ToString($h.ComputeHash($f)) -replace '-', '').ToLower() -ne $l[4]) { return $false }
    Add-Type -AssemblyName System.IO.Compression; [void](New-Item -ItemType Directory -Force $ou); $z = New-Object IO.Compression.ZipArchive (New-Object IO.MemoryStream (,$f)), ([IO.Compression.ZipArchiveMode]::Read)
    # le manifeste en dernier : c'est lui que Chrome regarde pour se recharger
    foreach ($e in @($z.Entries | Sort-Object { $_.FullName -eq 'manifest.json' })) {
        if ($e.FullName -notmatch '^[A-Za-z0-9._-]{1,60}$' -or $e.FullName -match '^\.+$') { continue }
        $s = $e.Open(); try { $m = New-Object IO.MemoryStream; $s.CopyTo($m); $c = Join-Path $ou $e.FullName; [IO.File]::WriteAllBytes($c + '.nouveau', $m.ToArray()); Move-Item ($c + '.nouveau') $c -Force } finally { $s.Dispose() }
    }
    $z.Dispose(); [IO.File]::WriteAllText($marque, $l[0]); return $true
}

# --- la liaison avec l'A13 ---
function Coder($h) { ($h.GetEnumerator() | ForEach-Object { $_.Key + '=' + [Uri]::EscapeDataString([string]$_.Value) }) -join '&' }
function Demander([string]$chemin, $champs, [string]$jeton) {
    $c = [Text.Encoding]::UTF8.GetBytes((Coder $champs)); $q = [Net.HttpWebRequest]::Create("http://$($script:adresse)/api/$chemin"); $q.Method = 'POST'; $q.Proxy = $null; $q.Timeout = 6000; $q.ReadWriteTimeout = 6000; $q.KeepAlive = $false; $q.AllowAutoRedirect = $false; $q.ServicePoint.Expect100Continue = $false; $q.ContentType = 'application/x-www-form-urlencoded'
    if ($jeton) { $q.Headers['Authorization'] = "Bearer $jeton" }; $q.ContentLength = $c.Length; $s = $q.GetRequestStream(); $s.Write($c, 0, $c.Length); $s.Close()
    try { $r = $q.GetResponse() } catch { $x = $_.Exception; while ($x -and $x -isnot [Net.WebException]) { $x = $x.InnerException }; if ($x -and $x.Response) { $r = $x.Response } else { throw } }
    $l = New-Object IO.StreamReader($r.GetResponseStream(), [Text.Encoding]::UTF8); $t = $l.ReadToEnd(); $code = [int]$r.StatusCode; $r.Close(); return @{ code = $code; json = ($t | ConvertFrom-Json) }
}
function Proteger([string]$t) { ConvertFrom-SecureString (ConvertTo-SecureString $t -AsPlainText -Force) }
function Ouvrir-Secret([string]$t) { (New-Object Management.Automation.PSCredential 'a', (ConvertTo-SecureString $t)).GetNetworkCredential().Password }
function Jumeler {
    Write-Host ''; Write-Host "Sur l'A13 : Réglages d'Ariane, puis « Connecter un appareil »."
    while ($true) {
        $a = (Read-Host "Adresse affichée sur l'A13 (ex. 192.168.1.20:8787)").Trim() -replace '^https?://', '' -replace '/.*$', ''; if ($a -notmatch ':') { $a += ':8787' }; if ($a -notmatch '^[\d.]+:\d+$') { Write-Host "Cette adresse n'a pas la bonne forme."; continue }
        $script:adresse = $a; $code = (Read-Host 'Code à 6 chiffres') -replace '\D', ''
        try { $r = Demander 'pair' @{ code = $code } '' } catch { Write-Host "L'A13 ne répond pas. Vérifie que le PC est sur le même Wi-Fi."; continue }
        if ($r.code -ne 200) { Write-Host $r.json.error; continue }
        [IO.File]::WriteAllLines($Lien, @($a, (Proteger $r.json.token))); Write-Host "C'est connecté."; return $r.json.token
    }
}
function Installer-Demarrage([bool]$oui) {
    $r = Join-Path ([Environment]::GetFolderPath('Startup')) 'Ariane.lnk'
    if (-not $oui) { if (Test-Path $r) { Remove-Item $r }; return }
    $ici = Join-Path $Dossier 'Ariane-PC.ps1'; if ($PSCommandPath -ne $ici) { Copy-Item $PSCommandPath $ici -Force }
    $w = New-Object -ComObject WScript.Shell; $s = $w.CreateShortcut($r); $s.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"; $s.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ici`" -Mode fond"; $s.WindowStyle = 7; $s.Save()
}
function Un-Tour([string]$jeton, $etat) {
    $r = Demander 'pc' $etat $jeton; if ($r.code -eq 401) { return $false }
    if ($r.code -eq 200) { foreach ($o in @($r.json.do)) { if ($o) { try { Faire $o } catch { Write-Host $_.Exception.Message } } } }
    return $true
}
function Etat([bool]$claude) {
    $e = Mesurer; $e.pc = [string]$env:COMPUTERNAME
    if ($claude -or -not $script:cl) { try { $script:cl = Suivre-Claude (Join-Path ([Environment]::GetFolderPath('UserProfile')) '.claude/projects') } catch { if (-not $script:cl) { $script:cl = @{ actives = 0; projets = ''; cinq = 0; jour = 0 } } } }
    $e.actives = $script:cl.actives; $e.projets = $script:cl.projets; $e.cinq = $script:cl.cinq; $e.jour = $script:cl.jour
    $b = Lire-Boutons; $e.boutons = (@($b.Keys | Select-Object -First 40 | ForEach-Object { $(if ($b[$_].espace) { 'e' } else { 'b' }) + $_ }) -join "`n"); return $e
}
if ($Mode -eq 'charger') { return }

[void][IO.Directory]::CreateDirectory($Dossier)
if ($Mode -eq 'retirer') { Installer-Demarrage $false; if (Test-Path $Lien) { Remove-Item $Lien }; Write-Host 'Ariane ne démarre plus avec ce PC, et la connexion est oubliée.'; return }
$seul = New-Object Threading.Mutex($false, 'Local\ArianePC'); $libre = $false; try { $libre = $seul.WaitOne(0) } catch [Threading.AbandonedMutexException] { $libre = $true }
if (-not $libre) { Write-Host 'Ariane tourne déjà sur ce PC.'; Start-Sleep 3; return }
Charger-Windows; $jeton = ''
if (Test-Path $Lien) { try { $l = [IO.File]::ReadAllLines($Lien); $script:adresse = $l[0]; $jeton = Ouvrir-Secret $l[1] } catch { $jeton = '' } }
if ($Mode -notin 'fond', 'suite') {
    Write-Host 'Ariane, sur ton PC'
    if (-not $jeton -or (Read-Host "Déjà connecté à l'A13. Entrée pour garder, ou N pour changer") -match '^[nN]') { $jeton = Jumeler }
    [void](Lire-Boutons); Installer-Demarrage ((Read-Host 'Démarrer Ariane avec Windows ? (O/N)') -match '^[oO]')
    Write-Host ''; Write-Host "Tes boutons se changent dans : $Liste"; Write-Host 'Laisse cette fenêtre ouverte. Ferme-la pour couper Ariane sur ce PC.'
}
if (-not $jeton) { return }
$i = 0; $verif = [DateTime]::MinValue
while ($true) {
    if ($PSCommandPath -and [DateTime]::Now -gt $verif) {
        $verif = [DateTime]::Now.AddHours(1)
        try { if (Tenir-Extension $Extension) { Write-Host "Ariane in Chrome est à jour dans : $Extension" } } catch { }
        try { if (Mettre-A-Jour $PSCommandPath) { $ici = Join-Path $Dossier 'Ariane-PC.ps1'; if ((Test-Path $ici) -and $ici -ne $PSCommandPath) { Copy-Item $PSCommandPath $ici -Force }; Write-Host 'Ariane a été mise à jour sur ce PC. Elle redémarre.'; $seul.ReleaseMutex(); $seul.Dispose(); & $PSCommandPath -Mode suite; return } } catch { }
    }
    try { if (-not (Un-Tour $jeton (Etat ($i % 30 -eq 0)))) { if (Test-Path $Lien) { Remove-Item $Lien }; Write-Host "L'A13 a oublié ce PC. Relance Ariane-PC pour le reconnecter."; Start-Sleep 5; return }; Start-Sleep -Milliseconds 1000 } catch { Start-Sleep 5 }
    $i++
}
