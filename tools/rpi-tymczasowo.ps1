# Tymczasowy dostep SSH do Raspberry Pi (takze dla agenta Claude Code)
# z cudzego (szkolnego) komputera, bez zostawiania kluczy i loginow.
# Klucz, konfiguracja SSH i known_hosts leza tylko w %TEMP%\rpi-tymczasowy,
# nic nie trafia do %USERPROFILE%\.ssh. Haslo konta na Raspberry Pi wpisujesz
# sam, raz, przy -Akcja Zaloguj - agent hasel nie wpisuje, laczy sie kluczem.
#
# Raspberry Pi jest wspolne z inna grupa: zasady w docs\etap3-uruchomienie.md.
# Adresu Raspberry Pi nie zapisujemy w repozytorium.
#
# Uzycie (z katalogu glownego repozytorium):
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Zaloguj -Adres ADRES -Uzytkownik KONTO
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Wgraj
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Wykonaj -Polecenie "uname -a"
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Status
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\rpi-tymczasowo.ps1 -Akcja Wyloguj
#
# Wgraj = kopia biezacego commita (git archive HEAD) do ~/szkola-zdalne-sterowanie
# na Raspberry Pi i uruchomienie server/deploy/instaluj.sh. Gdy na Raspberry Pi
# jest klon gita, zamiast kopii robi git pull --ff-only.
# Wyloguj = usuniecie naszego klucza z ~/.ssh/authorized_keys na Raspberry Pi
# i skasowanie %TEMP%\rpi-tymczasowy.
# W -Polecenie nie uzywaj cudzyslowow " (Windows PowerShell 5.1 psuje je
# w argumentach programow) - tylko apostrofy '.

param(
    [ValidateSet('Zaloguj', 'Wgraj', 'Wykonaj', 'Status', 'Wyloguj')]
    [string]$Akcja = 'Status',
    [string]$Adres,
    [string]$Uzytkownik,
    [string]$Polecenie
)

$ErrorActionPreference = 'Stop'
$Baza = Join-Path $env:TEMP 'rpi-tymczasowy'
$Klucz = Join-Path $Baza 'klucz'
$Konfig = Join-Path $Baza 'ssh_config'
$Znacznik = Join-Path $Baza 'znacznik.txt'
$SshPrzed = Join-Path $Baza 'ssh-przed.txt'
$NaRpi = Join-Path $Baza 'klucz-na-rpi.txt'
$KatalogSsh = Join-Path $env:USERPROFILE '.ssh'

if (-not (Get-Command ssh.exe -ErrorAction SilentlyContinue)) {
    throw 'Brak ssh.exe (klient OpenSSH w Windows).'
}

function Polacz-Kluczem([string]$Komenda) {
    # BatchMode: bez pytania o haslo, wiec agent nigdy nie zawiesi sie na monicie
    & ssh.exe -F $Konfig -o BatchMode=yes rpi $Komenda
}

switch ($Akcja) {
    'Zaloguj' {
        if (-not $Adres -or -not $Uzytkownik) {
            throw 'Podaj -Adres (adres IP albo nazwa.local) i -Uzytkownik (konto na Raspberry Pi).'
        }
        if ($Adres -ceq 'ADRES' -or $Uzytkownik -ceq 'KONTO') {
            throw 'Zamiast ADRES i KONTO wpisz prawdziwy adres Raspberry Pi i nazwe konta.'
        }
        # -cmatch: nazwy kont w Linuksie sa malymi literami
        if ($Adres -notmatch '^[A-Za-z0-9.:-]+$' -or $Uzytkownik -cnotmatch '^[a-z_][a-z0-9_-]*$') {
            throw 'Niepoprawny adres albo nazwa konta (konto: male litery, cyfry, _ i -).'
        }
        New-Item -ItemType Directory -Force $Baza | Out-Null
        # Czy %USERPROFILE%\.ssh byl przed logowaniem (Wyloguj ostrzeze, jesli powstal)
        if (-not (Test-Path $SshPrzed)) { Set-Content $SshPrzed ([int](Test-Path $KatalogSsh)) }

        if (-not (Test-Path $Klucz)) {
            $id = 'claude-tymczasowy-' + (Get-Date -Format 'yyyyMMddHHmmss')
            Set-Content $Znacznik $id
            & ssh-keygen.exe -q -t ed25519 -N '""' -C $id -f $Klucz
            if ($LASTEXITCODE -ne 0) { throw 'ssh-keygen nie utworzyl klucza.' }
        }
        $id = (Get-Content $Znacznik).Trim()

        $konfiguracja = @(
            'Host rpi',
            "    HostName $Adres",
            "    User $Uzytkownik",
            "    IdentityFile `"$Klucz`"",
            '    IdentitiesOnly yes',
            "    UserKnownHostsFile `"$(Join-Path $Baza 'known_hosts')`"",
            '    StrictHostKeyChecking accept-new',
            '    LogLevel ERROR',
            '    ConnectTimeout 10',
            '    ServerAliveInterval 15'
        )
        Set-Content -Path $Konfig -Value $konfiguracja -Encoding ASCII

        $pub = (Get-Content "$Klucz.pub" -Raw).Trim()
        Write-Host ''
        Write-Host "ssh zapyta o haslo konta $Uzytkownik na Raspberry Pi - wpisz je tutaj (nie jest nigdzie zapisywane)."
        Write-Host ''
        $dodaj = "umask 077 && mkdir -p ~/.ssh && touch ~/.ssh/authorized_keys && (grep -q $id ~/.ssh/authorized_keys || echo '$pub' >> ~/.ssh/authorized_keys)"
        & ssh.exe -F $Konfig rpi $dodaj
        if ($LASTEXITCODE -ne 0) {
            throw 'Nie udalo sie dodac klucza (haslo, adres, siec?). Popraw i uruchom ponownie albo -Akcja Wyloguj.'
        }
        Set-Content $NaRpi $Adres
        Polacz-Kluczem 'echo Polaczono kluczem: $(whoami)@$(hostname)'
        if ($LASTEXITCODE -ne 0) { throw 'Klucz dodany, ale logowanie kluczem nie dziala.' }
        Write-Host ''
        Write-Host 'Agent laczy sie poleceniem:'
        Write-Host "  ssh.exe -F `"$Konfig`" -o BatchMode=yes rpi 'POLECENIE'"
        Write-Host 'Po pracy koniecznie: -Akcja Wyloguj'
    }
    'Wgraj' {
        if (-not (Test-Path $NaRpi)) { throw 'Brak dostepu - najpierw -Akcja Zaloguj.' }
        $repo = Split-Path -Parent $PSScriptRoot
        $cel = 'szkola-zdalne-sterowanie'
        if (git -C $repo status --porcelain) {
            Write-Warning 'Sa niezatwierdzone zmiany - na Raspberry Pi trafi tylko ostatni commit.'
        }
        Polacz-Kluczem "test -d ~/$cel/.git"
        if ($LASTEXITCODE -eq 0) {
            Write-Host "Na Raspberry Pi jest klon gita - git pull --ff-only"
            Polacz-Kluczem "git -C ~/$cel pull --ff-only"
            if ($LASTEXITCODE -ne 0) { throw 'git pull na Raspberry Pi nie powiodl sie.' }
        } else {
            $wersja = (git -C $repo rev-parse --short HEAD).Trim()
            Write-Host "Kopiuje commit $wersja do ~/$cel"
            & git -C $repo archive --format=tar -o (Join-Path $Baza 'kod.tar') HEAD
            if ($LASTEXITCODE -ne 0) { throw 'git archive nie powiodl sie.' }
            Push-Location $Baza
            try { & scp.exe -F ssh_config -o BatchMode=yes -q kod.tar rpi:kod-zdalne.tar } finally { Pop-Location }
            if ($LASTEXITCODE -ne 0) { throw 'Kopiowanie na Raspberry Pi nie powiodlo sie.' }
            Remove-Item (Join-Path $Baza 'kod.tar')
            Polacz-Kluczem "mkdir -p ~/$cel && tar -xf ~/kod-zdalne.tar -C ~/$cel && rm ~/kod-zdalne.tar && echo $wersja > ~/$cel/WERSJA.txt"
            if ($LASTEXITCODE -ne 0) { throw 'Rozpakowanie na Raspberry Pi nie powiodlo sie.' }
        }
        Polacz-Kluczem "bash ~/$cel/server/deploy/instaluj.sh"
        exit $LASTEXITCODE
    }
    'Wykonaj' {
        if (-not (Test-Path $Konfig)) { throw 'Brak dostepu - najpierw -Akcja Zaloguj.' }
        if (-not $Polecenie) { throw 'Podaj -Polecenie.' }
        Polacz-Kluczem $Polecenie
        exit $LASTEXITCODE
    }
    'Status' {
        if (-not (Test-Path $Konfig)) { Write-Host 'Brak tymczasowego dostepu - nic nie jest skonfigurowane.'; break }
        Write-Host "Konfiguracja: $Konfig"
        Polacz-Kluczem 'echo Polaczenie dziala: $(whoami)@$(hostname)'
        if ($LASTEXITCODE -ne 0) { Write-Warning 'Brak polaczenia kluczem (Raspberry Pi wylaczone, inna siec albo klucz usuniety).' }
    }
    'Wyloguj' {
        if ((Test-Path $Konfig) -and (Test-Path $Znacznik) -and (Test-Path $NaRpi)) {
            $id = (Get-Content $Znacznik).Trim()
            Polacz-Kluczem "sed -i '/$id/d' ~/.ssh/authorized_keys"
            if ($LASTEXITCODE -eq 0) {
                Write-Host 'Usunieto nasz klucz z ~/.ssh/authorized_keys na Raspberry Pi.'
            } else {
                Write-Warning "Brak polaczenia - na Raspberry Pi zostal wpis $id w ~/.ssh/authorized_keys. Bez klucza prywatnego jest bezuzyteczny, ale usun go przy okazji."
            }
        }
        $sprawdz = (Test-Path $SshPrzed) -and ((Get-Content $SshPrzed) -eq '0')
        if (Test-Path $Baza) { Remove-Item $Baza -Recurse -Force }
        Write-Host "Usunieto $Baza (klucz, konfiguracja, known_hosts)."
        if ($sprawdz -and (Test-Path $KatalogSsh)) {
            Write-Warning "Powstal katalog $KatalogSsh (tego skryptu nie uzywa) - sprawdz recznie."
        }
        Write-Host 'Gotowe.'
    }
}
