# Suivi des trophees pour theHunter: Call of the Wild (Windows 10/11, rien a installer).
# Lit le journal de chasse du jeu (fichier de sauvegarde, en lecture seule) et affiche en haut
# de l'ecran une icone par espece, coloree selon ta meilleure medaille :
#   gris = pas de medaille, bronze, argent, or, diamant.
# La medaille est celle que le jeu a lui-meme enregistree (elle tient compte du calibre, des organes, etc.).
# En mode challenge, les trophees valides a l'ecran de recolte (lus par potentiel.ps1) et les reglages manuels s'y ajoutent.
#
# Lance par COTW_Overlay.exe (avec potentiel.ps1).
# Choisir les especes affichees : modifier suivi.json (une ligne par espece).

$ErrorActionPreference = 'Stop'
$dossier = Split-Path -Parent $MyInvocation.MyCommand.Path
# journal de diagnostic (suivi_log.txt, recree a chaque lancement) : utile quand le suivi tourne sans fenetre
$fichierJournal = Join-Path $dossier 'suivi_log.txt'
try { Set-Content -Path $fichierJournal -Value ((Get-Date -Format 'HH:mm:ss') + ' demarrage') -Encoding ASCII } catch { }
function Journal([string]$m) { try { Add-Content -Path $fichierJournal -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding ASCII } catch { } }
trap { Journal ('ERREUR : ' + $_ + ' | ' + $_.InvocationInfo.PositionMessage); break }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32 {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vKey);
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int val, int size);
}
"@
Add-Type -ReferencedAssemblies System.Drawing, System.Windows.Forms -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public class OverlayForm : System.Windows.Forms.Form {
    // fenetre superposee : transparence par pixel, clics qui passent, jamais de focus, absente d'Alt+Tab
    protected override System.Windows.Forms.CreateParams CreateParams {
        get {
            System.Windows.Forms.CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x80000 | 0x20 | 0x80 | 0x08000000 | 0x8;
            return cp;
        }
    }
    protected override bool ShowWithoutActivation { get { return true; } }
}
public class BoutonForm : System.Windows.Forms.Form {
    // petit bouton flottant : transparence par pixel, ne prend pas le focus (le jeu reste actif), absent d'Alt+Tab
    protected override System.Windows.Forms.CreateParams CreateParams {
        get {
            System.Windows.Forms.CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x08000000 | 0x80 | 0x80000;
            return cp;
        }
    }
    protected override bool ShowWithoutActivation { get { return true; } }
}
public static class Layered {
    [StructLayout(LayoutKind.Sequential)] struct POINT { public int x; public int y; }
    [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx; public int cy; }
    [StructLayout(LayoutKind.Sequential, Pack = 1)] struct BLENDFUNCTION { public byte BlendOp; public byte BlendFlags; public byte SourceConstantAlpha; public byte AlphaFormat; }
    [StructLayout(LayoutKind.Sequential)] struct BITMAPINFOHEADER {
        public int biSize; public int biWidth; public int biHeight; public short biPlanes; public short biBitCount;
        public int biCompression; public int biSizeImage; public int biXPelsPerMeter; public int biYPelsPerMeter;
        public int biClrUsed; public int biClrImportant;
    }
    [DllImport("user32.dll", SetLastError = true)] static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pptSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr hWnd);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr hDC);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr hdc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr hObject);
    [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr hdc, ref BITMAPINFOHEADER pbmi, uint iUsage, out IntPtr ppvBits, IntPtr hSection, uint dwOffset);

    // bmp : image ARGB 32 bits ; la fenetre prend sa taille et son contenu (avec transparence)
    public static int Render(IntPtr hwnd, Bitmap bmp, int x, int y) {
        int err = 0;
        int w = bmp.Width, h = bmp.Height;
        BitmapData d = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        byte[] px = new byte[w * h * 4];
        for (int row = 0; row < h; row++) {
            Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)row * d.Stride), px, row * w * 4, w * 4);
        }
        bmp.UnlockBits(d);
        // UpdateLayeredWindow attend des couleurs pre-multipliees par l'alpha
        for (int i = 0; i + 3 < px.Length; i += 4) {
            int a = px[i + 3];
            if (a < 255) {
                px[i] = (byte)(px[i] * a / 255);
                px[i + 1] = (byte)(px[i + 1] * a / 255);
                px[i + 2] = (byte)(px[i + 2] * a / 255);
            }
        }
        BITMAPINFOHEADER bi = new BITMAPINFOHEADER();
        bi.biSize = Marshal.SizeOf(typeof(BITMAPINFOHEADER));
        bi.biWidth = w; bi.biHeight = -h; bi.biPlanes = 1; bi.biBitCount = 32; bi.biCompression = 0;
        IntPtr screenDc = GetDC(IntPtr.Zero);
        IntPtr memDc = CreateCompatibleDC(screenDc);
        IntPtr bits;
        IntPtr hBmp = CreateDIBSection(screenDc, ref bi, 0, out bits, IntPtr.Zero, 0);
        IntPtr old = IntPtr.Zero;
        try {
            if (hBmp == IntPtr.Zero) { return -1; }
            Marshal.Copy(px, 0, bits, px.Length);
            old = SelectObject(memDc, hBmp);
            SIZE size = new SIZE(); size.cx = w; size.cy = h;
            POINT src = new POINT();
            POINT dst = new POINT(); dst.x = x; dst.y = y;
            BLENDFUNCTION bf = new BLENDFUNCTION();
            bf.BlendOp = 0; bf.BlendFlags = 0; bf.SourceConstantAlpha = 255; bf.AlphaFormat = 1;
            if (!UpdateLayeredWindow(hwnd, screenDc, ref dst, ref size, memDc, ref src, 0, ref bf, 2)) { err = Marshal.GetLastWin32Error(); }
        } finally {
            if (old != IntPtr.Zero) { SelectObject(memDc, old); }
            if (hBmp != IntPtr.Zero) { DeleteObject(hBmp); }
            DeleteDC(memDc);
            ReleaseDC(IntPtr.Zero, screenDc);
        }
        return err;
    }
}
'@
[void][Win32]::SetProcessDPIAware()

# Les zones de lecture sont ecrites pour un ecran 1920x1080 ; sur un autre ecran 16:9 on les multiplie par ce facteur
# (meme calcul que potentiel.ps1 ; on peut le forcer avec "facteur" dans config.json, 0 = automatique).
$script:facteurEcran = 1.0
try {
    $fAuto = [double][System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width / 1920.0
    if ($fAuto -gt 0.3 -and $fAuto -lt 6) { $script:facteurEcran = $fAuto }
    $fCfg = Join-Path $dossier 'config.json'
    if (Test-Path $fCfg) {
        $cj = Get-Content $fCfg -Raw | ConvertFrom-Json
        if ($cj.facteur -and [double]$cj.facteur -gt 0) { $script:facteurEcran = [double]$cj.facteur }
    }
} catch { }

# ---------------------------------------------------------------- Reglages (suivi.json)
$fichierSuivi = Join-Path $dossier 'suivi.json'
if (-not (Test-Path $fichierSuivi)) {
    Write-Host 'suivi.json introuvable : il doit etre dans le meme dossier que suivi.ps1.'
    exit 1
}
$conf = Get-Content $fichierSuivi -Raw -Encoding UTF8 | ConvertFrom-Json
$posY = 8
if ($null -ne $conf.position_y) { $posY = [int]$conf.position_y }
$largPuce = 120
if ($conf.largeur_puce) { $largPuce = [int]$conf.largeur_puce }
$hautPuce = 22
if ($conf.hauteur_puce) { $hautPuce = [int]$conf.hauteur_puce }
$ecart = 4
$tailleIcone = 44
if ($conf.taille_icone) { $tailleIcone = [int]$conf.taille_icone }
# reglages modifies depuis le panneau : ils sont gardes dans suivi_reglages.json
$fichierReglages = Join-Path $dossier 'suivi_reglages.json'
$affiche = $true
$mode = 'toutes'
$choixReserve = 'aucune'
$parClasse = $false
$afficheNoms = $false
$affichePotentiel = $true
$afficheCompteur = $false
$seuilCompteur = 1
$tailleCompteur = 96
$miseEnAvant = $true
$nomsReserve = $false
$modeChallenge = $false
$compteurAuto = $false
$langue = ''
$script:recs = @{}
$script:brut = $null
$script:base = @{}
$fichierChallenge = Join-Path $dossier 'challenge.json'
$script:ensRes = @{}
$script:nomCompteur = 'TOUS LES ANIMAUX'
if (Test-Path $fichierReglages) {
    try {
        $r = Get-Content $fichierReglages -Raw | ConvertFrom-Json
        if ($null -ne $r.taille) { $tailleIcone = [int]$r.taille }
        if ($null -ne $r.affiche) { $affiche = [bool]$r.affiche }
        if ($r.mode -eq 'reserve') { $mode = 'reserve' }
        if ($r.reserve -and [string]$r.reserve -ne 'auto') { $choixReserve = [string]$r.reserve }
        if ($null -ne $r.classes) { $parClasse = [bool]$r.classes }
        if ($null -ne $r.noms) { $afficheNoms = [bool]$r.noms }
        if ($null -ne $r.potentiel) { $affichePotentiel = [bool]$r.potentiel }
        if ($null -ne $r.compteur) { $afficheCompteur = [bool]$r.compteur }
        if ($null -ne $r.taille_compteur) { $tailleCompteur = [Math]::Max(50, [Math]::Min(200, [int]$r.taille_compteur)) }
        if ($null -ne $r.noms_reserve) { $nomsReserve = [bool]$r.noms_reserve }
        if ($r.langue) { $langue = [string]$r.langue }
        if ($null -ne $r.compteur_auto) { $compteurAuto = [bool]$r.compteur_auto }
        if ($null -ne $r.challenge) { $modeChallenge = [bool]$r.challenge }
        if ($null -ne $r.avant) { $miseEnAvant = [bool]$r.avant }
        if ($null -ne $r.seuil) { $seuilCompteur = [Math]::Max(0, [Math]::Min(3, [int]$r.seuil)) }
    } catch { Write-Host 'suivi_reglages.json illisible : reglages par defaut.' }
}
# ---------------------------------------------------------------- Langue (fr / en)
if ($langue -ne 'fr' -and $langue -ne 'en') {
    $langue = 'en'
    # langue par defaut : anglais (changement possible dans la fenetre d'options)
}
$TXT = @{
  fr = @{
    titre = 'Suivi des trophées'; onglet1 = 'Affichage'; onglet2 = 'Réserve'; onglet3 = 'Compteur'; onglet4 = 'Challenge'
    sSuivi = 'SUIVI'; afficher = 'Afficher le suivi'
    classes = 'Classer par classe d''animaux (1 à 9)'; noms = 'Afficher le nom sous chaque icône'
    nomsres = 'Noms seulement pour la réserve choisie'; potentiel = 'POTENTIEL'; barrepot = 'Afficher la barre de potentiel'
    sAnimaux = 'ANIMAUX AFFICHÉS'; tous = 'Tous les animaux'; seulres = 'Seulement ceux de la réserve choisie'
    reschoisie = 'RÉSERVE CHOISIE'; avant = 'Mettre en avant les animaux de la réserve choisie'
    compteur = 'Afficher le compteur (pourcentage)'; compter = 'Compter les animaux avec au moins :'
    diamant = 'Diamant'; or = 'Or'; argent = 'Argent'; bronze = 'Bronze'
    cauto = 'Adapter automatiquement à la taille des icônes'; tcompteur = 'Taille du compteur : '; tailleic = 'Taille des icônes : '
    limitee = ' (limitée à {0} px)'
    challenge = 'Mode challenge'
    manuel = 'Réglage manuel (trophée non compté)'; ajouter = 'Appliquer'; rien = 'Rien'; optbtn = 'Options'
    nouveauch = 'Nouveau challenge (remise à zéro)'; quitter = 'Quitter'; bas = 'Réglages enregistrés automatiquement.'
    redem = 'Redémarre pour appliquer la langue.'
    confirm = 'Repartir de zéro ? Tous tes trophées actuels seront ignorés par le mode challenge.'; confirmt = 'Nouveau challenge'
    toutani = 'TOUS LES ANIMAUX'; resno = 'Réserve n° '; chtag = 'CHALLENGE'
  }
  en = @{
    titre = 'Trophy tracker'; onglet1 = 'Display'; onglet2 = 'Reserve'; onglet3 = 'Counter'; onglet4 = 'Challenge'
    sSuivi = 'TRACKER'; afficher = 'Show the tracker'
    classes = 'Sort by animal class (1 to 9)'; noms = 'Show the name under each icon'
    nomsres = 'Names only for the selected reserve'; potentiel = 'POTENTIAL'; barrepot = 'Show the potential bar'
    sAnimaux = 'ANIMALS SHOWN'; tous = 'All animals'; seulres = 'Only those of the selected reserve'
    reschoisie = 'SELECTED RESERVE'; avant = 'Highlight the animals of the selected reserve'
    compteur = 'Show the counter (percentage)'; compter = 'Count animals with at least:'
    diamant = 'Diamond'; or = 'Gold'; argent = 'Silver'; bronze = 'Bronze'
    cauto = 'Automatically match the icon size'; tcompteur = 'Counter size: '; tailleic = 'Icon size: '
    limitee = ' (limited to {0} px)'
    challenge = 'Challenge mode'
    manuel = 'Manual setting (trophy not counted)'; ajouter = 'Apply'; rien = 'None'; optbtn = 'Options'
    nouveauch = 'New challenge (reset to zero)'; quitter = 'Quit'; bas = 'Settings are saved automatically.'
    redem = 'Restart to apply the language.'
    confirm = 'Start from zero? All your current trophies will be ignored by challenge mode.'; confirmt = 'New challenge'
    toutani = 'ALL ANIMALS'; resno = 'Reserve #'; chtag = 'CHALLENGE'
  }
}
function T([string]$k) {
    $v = $TXT[$script:langue][$k]
    if ($null -eq $v) { $v = $TXT['fr'][$k] }
    return $v
}
$script:langue = $langue
$script:nomCompteur = T 'toutani'

function Sauver-Reglages {
    try {
        $o = '{ "taille": ' + [int]$script:tailleIcone + ', "affiche": ' + ($(if ($script:affiche) { 'true' } else { 'false' })) + ', "mode": "' + $script:mode + '", "reserve": "' + $script:choixReserve + '", "classes": ' + ($(if ($script:parClasse) { 'true' } else { 'false' })) + ', "noms": ' + ($(if ($script:afficheNoms) { 'true' } else { 'false' })) + ', "potentiel": ' + ($(if ($script:affichePotentiel) { 'true' } else { 'false' })) + ', "compteur": ' + ($(if ($script:afficheCompteur) { 'true' } else { 'false' })) + ', "seuil": ' + [int]$script:seuilCompteur + ', "taille_compteur": ' + [int]$script:tailleCompteur + ', "avant": ' + ($(if ($script:miseEnAvant) { 'true' } else { 'false' })) + ', "noms_reserve": ' + ($(if ($script:nomsReserve) { 'true' } else { 'false' })) + ', "challenge": ' + ($(if ($script:modeChallenge) { 'true' } else { 'false' })) + ', "compteur_auto": ' + ($(if ($script:compteurAuto) { 'true' } else { 'false' })) + ', "langue": "' + $script:langue + '" }'
        Set-Content -Path $fichierReglages -Value $o -Encoding ASCII
        Set-Content -Path (Join-Path $dossier 'potentiel_actif.txt') -Value $(if ($script:affichePotentiel) { '1' } else { '0' }) -Encoding ASCII
    } catch { }
}

# un trophee est identifie par son score + son rang (le reste de l'enregistrement peut etre reecrit par le jeu)
# ancien format de challenge.json : 48 caracteres hex + '|' + rang -> converti en 8 caracteres (score) + '|' + rang
function Cle-Trophee([string]$x) {
    $p = $x.Split('|')
    if ($p[0].Length -gt 8) {
        $h = $p[0].ToLower().Substring(32, 8)
        return ($h.Substring(6, 2) + $h.Substring(4, 2) + $h.Substring(2, 2) + $h.Substring(0, 2) + '|' + $p[1])
    }
    return $x.ToLower()
}
# etat de depart du challenge (challenge.json) : les trophees deja presents ne comptent pas
if (Test-Path $fichierChallenge) {
    try {
        $bj = Get-Content $fichierChallenge -Raw | ConvertFrom-Json
        foreach ($pp in $bj.PSObject.Properties) {
            $conv = @()
            foreach ($v in @($pp.Value)) { $conv += (Cle-Trophee ([string]$v)) }
            $script:base[[string]$pp.Name] = $conv
        }
    } catch { Write-Host 'challenge.json illisible : challenge ignore.' }
}

# liste suivie : nom affiche + empreinte (hash) interne de l'espece dans la sauvegarde
$suivies = @()
foreach ($e in $conf.especes) {
    if (-not $e.hash) { continue }
    try {
        $h = [Convert]::ToUInt32(([string]$e.hash).Replace('0x', '').Replace('0X', ''), 16)
        $cles = @([string]$h)
        foreach ($a in @($e.hash_alt)) {
            if ($a) { $cles += [string][Convert]::ToUInt32(([string]$a).Replace('0x', '').Replace('0X', ''), 16) }
        }
        $nomAff = [string]$e.nom
        if ($langue -eq 'en' -and $e.en) { $nomAff = [string]$e.en }
        $suivies += @{ nom = $nomAff; cle = [string]$h; cles = $cles; icone = [string]$e.icone; pop = [string]$e.pop; classe = [int]$e.classe; ocr = @($e.ocr | ForEach-Object { [string]$_ }) }
    } catch {
        Write-Host ('Empreinte illisible pour ' + $e.nom + ' : ' + $e.hash)
    }
}
Write-Host ('Especes suivies : ' + $suivies.Count)
if ($suivies.Count -eq 0) { Write-Host 'Aucune espece dans suivi.json.'; exit 1 }

function Couleur([string]$hex) { [System.Drawing.ColorTranslator]::FromHtml($hex) }
# rang enregistre par le jeu : 0 diamant, 1 or, 2 argent, 3 bronze, 4 aucune medaille
$couleurRang = @{ 0 = '#8fe3fd'; 1 = '#ffc42e'; 2 = '#d0d0d0'; 3 = '#c97a33' }
# degrades metalliques des icones (haut -> bas) : reflet clair, teinte vive, ombre, petit reflet du bas
$stopsRang = @{
    0 = @('#F2FCFF', '#9BE8FF', '#4DB6DE', '#B5F0FF')
    1 = @('#FFF1B0', '#F7C93E', '#C98F1E', '#EBBE4A')
    2 = @('#F6F8FA', '#D3DADF', '#A0AAB4', '#C4CCD3')
    3 = @('#F4B885', '#D9853C', '#9A5320', '#D08A4C')
}
function Couleur-Degrade([int]$rg, [double]$tt) {
    $st = $stopsRang[$rg]
    $pos = [Math]::Max(0.0, [Math]::Min(2.9999, $tt * 3.0))
    $ia = [int][Math]::Floor($pos)
    $fr2 = $pos - $ia
    $ca = [System.Drawing.ColorTranslator]::FromHtml($st[$ia])
    $cb2 = [System.Drawing.ColorTranslator]::FromHtml($st[$ia + 1])
    return [System.Drawing.Color]::FromArgb(255, [int]($ca.R + ($cb2.R - $ca.R) * $fr2), [int]($ca.G + ($cb2.G - $ca.G) * $fr2), [int]($ca.B + ($cb2.B - $ca.B) * $fr2))
}
$nomRang = @{ 0 = 'diamant'; 1 = 'or'; 2 = 'argent'; 3 = 'bronze'; 4 = 'aucune medaille' }

# Icones des animaux : dossier "icones" a cote du script (ou "dossier_icones" dans suivi.json)
function Trouver-Icones {
    if ($conf.dossier_icones -and (Test-Path ([string]$conf.dossier_icones))) { return [string]$conf.dossier_icones }
    $local = Join-Path $dossier 'icones'
    if (Test-Path $local) { return $local }
    return $null
}
$dossierIcones = Trouver-Icones
$images = @{}
$flux = @()
if ($dossierIcones) {
    foreach ($s in $suivies) {
        if (-not $s.icone) { continue }
        $f = Join-Path $dossierIcones ($s.icone + '.png')
        if (-not (Test-Path $f)) { $f = Join-Path $dossierIcones ($s.icone + '_frame.png') }
        if (-not (Test-Path $f)) { continue }
        try {
            $octets = [System.IO.File]::ReadAllBytes($f)
            $m = [System.IO.MemoryStream]::new($octets)
            $flux += $m
            $images[$s.cle] = [System.Drawing.Image]::FromStream($m)
        } catch { Write-Host ('Icone illisible : ' + $f) }
    }
    Write-Host ('Icones chargees : ' + $images.Count + ' (dossier ' + $dossierIcones + ')')
} else {
    Write-Host 'Dossier d''icones introuvable : affichage avec les noms. (voir "dossier_icones" dans suivi.json)'
}
$modeIcones = ($images.Count -gt 0)
if ($modeIcones) {
    $largT = $tailleIcone; $hautT = $tailleIcone
    $ecart = 2
} else {
    $largT = $largPuce; $hautT = $hautPuce
}

# Police : la plus proche de celle du jeu parmi celles installees
$nomPolice = 'Arial'
$installees = (New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }
foreach ($cand in @('Bahnschrift SemiBold Condensed', 'Bahnschrift Condensed', 'Arial Narrow')) {
    if ($installees -contains $cand) { $nomPolice = $cand; break }
}
if ($conf.police) { $nomPolice = [string]$conf.police }
function Nouvelle-Police([single]$taille) {
    try { return New-Object System.Drawing.Font($nomPolice, $taille, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel) }
    catch { return New-Object System.Drawing.Font('Arial', $taille, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel) }
}

# ---------------------------------------------------------------- Lecture de la sauvegarde
function Trouver-Sauvegarde {
    if ($conf.fichier) { return [string]$conf.fichier }
    $racines = @([Environment]::GetFolderPath('MyDocuments'), (Join-Path $env:USERPROFILE 'Documents'), (Join-Path $env:USERPROFILE 'OneDrive\Documents')) | Select-Object -Unique
    $trouves = @()
    foreach ($r in $racines) {
        $base = Join-Path $r 'Avalanche Studios\COTW\Saves'
        if (-not (Test-Path $base)) { continue }
        foreach ($d in (Get-ChildItem $base -Directory)) {
            $f = Join-Path $d.FullName 'hunting_log_adf'
            if (Test-Path $f) { $trouves += Get-Item $f }
        }
    }
    if ($trouves.Count -eq 0) { return $null }
    return ($trouves | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
}

# Renvoie une table empreinte-d-espece -> meilleur rang (0 diamant ... 4 aucune medaille).
# Le fichier : en-tete "SAVE", puis un bloc zlib qui contient le journal de chasse. Pour chaque espece,
# une entree de 24 octets (empreinte, pointeur, nombre de trophees) ; ses trophees (jusqu'a 5) sont
# a pointeur + 97, par blocs de 24 octets dont les 4 derniers octets sont le rang de la medaille.
function Lire-Sauvegarde([string]$chemin) {
    $fs = [System.IO.FileStream]::new($chemin, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $b = New-Object 'byte[]' $fs.Length
        $lu = 0
        while ($lu -lt $b.Length) {
            $n = $fs.Read($b, $lu, $b.Length - $lu)
            if ($n -le 0) { break }
            $lu += $n
        }
    } finally { $fs.Dispose() }
    $debut = -1
    for ($i = 16; $i -lt 64; $i++) {
        if ($b[$i] -eq 0x78 -and ($b[$i + 1] -eq 0x01 -or $b[$i + 1] -eq 0x9c -or $b[$i + 1] -eq 0xda)) { $debut = $i; break }
    }
    if ($debut -lt 0) { throw 'format de sauvegarde inattendu' }
    $ms = [System.IO.MemoryStream]::new($b, [int]($debut + 2), [int]($b.Length - $debut - 2))
    $ds = New-Object System.IO.Compression.DeflateStream($ms, [System.IO.Compression.CompressionMode]::Decompress)
    $sortie = New-Object System.IO.MemoryStream
    $ds.CopyTo($sortie)
    $d = $sortie.ToArray()
    $ds.Dispose(); $ms.Dispose(); $sortie.Dispose()

    $res = @{}
    $script:recs = @{}
    $n = $d.Length
    for ($i = 100; $i -le $n - 24; $i++) {
        if ($d[$i + 4] -ne 0 -or $d[$i + 5] -ne 0 -or $d[$i + 6] -ne 0 -or $d[$i + 7] -ne 0) { continue }
        if ($d[$i + 12] -ne 0x18 -or $d[$i + 13] -ne 0) { continue }
        $h = [BitConverter]::ToUInt32($d, $i)
        $ptr = [BitConverter]::ToUInt32($d, $i + 8)
        $cnt = [BitConverter]::ToUInt32($d, $i + 16)
        $hi = [BitConverter]::ToUInt32($d, $i + 20)
        if ($h -eq 0 -or $hi -ne 0 -or $cnt -lt 1 -or $cnt -gt 10 -or $ptr -lt 200) { continue }
        if (($ptr + 97 + 24 * $cnt) -gt $n) { continue }
        $meilleur = 4
        $liste24 = @()
        for ($k = 0; $k -lt $cnt; $k++) {
            $o = [int]($ptr + 97 + 24 * $k)
            $rk = [BitConverter]::ToUInt32($d, $o + 20)
            if ($rk -le 4 -and $rk -lt $meilleur) { $meilleur = [int]$rk }
            $liste24 += (('{0:x8}' -f [BitConverter]::ToUInt32($d, $o + 16)) + '|' + $rk)
        }
        $res[[string]$h] = $meilleur
        $script:recs[[string]$h] = $liste24
    }
    return $res
}

# largeur de la pastille "CHALLENGE" (texte + marges)
function Largeur-Pastille {
    $bm = New-Object System.Drawing.Bitmap 1, 1
    $gm = [System.Drawing.Graphics]::FromImage($bm)
    $fm = New-Object System.Drawing.StringFormat ([System.Drawing.StringFormat]::GenericTypographic)
    $pm = Nouvelle-Police 13
    try { return ($gm.MeasureString((T 'chtag'), $pm, 1000, $fm).Width + 20) }
    finally { $pm.Dispose(); $fm.Dispose(); $gm.Dispose(); $bm.Dispose() }
}

# ---------------------------------------------------------------- Affichage
$ecran = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
function Calculer-Badge([int]$tb) {
    $tb = [Math]::Max(50, [Math]::Min(200, $tb))
    $script:tBadge = $tb
    $script:fLegende = [int][Math]::Max(10, [Math]::Round($tb * 0.15))
    $lw = [int]($script:nomCompteur.Length * $script:fLegende * 0.68) + 8
    $script:wBadge = [Math]::Max($tb + 4, $lw)
    $script:gapLeg = [int][Math]::Max(8, [Math]::Round($tb * 0.09))
    $script:hBadge = $tb + $script:fLegende + 12 + $script:gapLeg
    if ($script:modeChallenge) { $script:hBadge = $script:hBadge + 26 }
    $script:decX = $script:wBadge + 10
}

function Mise-En-Page {
    $n = $script:liste.Count
    $hn = 0
    if ($script:afficheNoms) { $hn = 26 }
    # compteur (hexagone) a gauche : sa largeur est retiree de la place disponible
    $script:decX = 0
    $script:tBadge = 0
    $script:wBadge = 0
    $script:hBadge = 0
    if ($script:afficheCompteur) {
        if ($script:compteurAuto) { Calculer-Badge ([int][Math]::Round($script:tailleIcone * 1.7)) }
        else { Calculer-Badge ([int]$script:tailleCompteur) }
    }
    # pastille CHALLENGE a gauche des icones (quand le compteur n'est pas affiche) : sa largeur est retiree de la place disponible
    if ($script:modeChallenge -and -not $script:afficheCompteur) { $script:decX = [int][Math]::Ceiling((Largeur-Pastille)) + 8 }
    # largeur disponible : tout l'ecran (moins l'hexagone)
    $budget = [Math]::Max(100, [int]($ecran.Width - $script:decX - 8))
    $script:tailleEff = $script:tailleIcone
    if ($modeIcones) {
        # on reduit la taille si les icones depasseraient de l'ecran (au plus 70 % de la hauteur)
        $tt = [int]$script:tailleIcone
        $hMax = [int]($ecran.Height * 0.7)
        while ($tt -gt 24) {
            $pl0 = [Math]::Max(1, [int][Math]::Floor($budget / ($tt + $ecart)))
            $lig0 = [int][Math]::Ceiling($n / $pl0)
            if (($lig0 * ($tt + $hn + $ecart)) -le $hMax) { break }
            $tt = $tt - 1
        }
        $script:tailleEff = $tt
        $script:largT = $tt; $script:hautT = $tt
    }
    if ($script:afficheCompteur -and $script:compteurAuto) {
        Calculer-Badge ([int][Math]::Round($script:tailleEff * 1.7))
        $budget = [Math]::Max(100, [int]($ecran.Width - $script:decX - 8))
    }
    # lignes d'icones, de longueur egale (l'ordre, eventuellement par classe, est decide dans Recalculer-Liste)
    $lignes = @()
    $parL = [Math]::Max(1, [int][Math]::Floor($budget / ($script:largT + $ecart)))
    $nbLig = [Math]::Max(1, [int][Math]::Ceiling($n / $parL))
    $parL = [Math]::Max(1, [int][Math]::Ceiling($n / $nbLig))
    for ($j = 0; $j -lt $n; $j += $parL) {
        $lignes += ,@($j..([Math]::Min($j + $parL, $n) - 1))
    }
    $script:lignes = $lignes
    $script:nLignes = $lignes.Count
    $mx = 1
    foreach ($l in $lignes) { if ($l.Count -gt $mx) { $mx = $l.Count } }
    $script:nCols = $mx
    $script:LARGEUR = $script:decX + $script:nCols * ($script:largT + $ecart) - $ecart + 4
    $script:hautNom = 0
    if ($script:afficheNoms) { $script:hautNom = 26 }
    $script:hautLigne = $script:hautT + $script:hautNom + $ecart
    $script:hautTag = 0
    $script:HAUTEUR = $script:hautTag + $script:nLignes * $script:hautLigne - $ecart + 4
    if ($script:HAUTEUR -lt ($script:hBadge + 4)) { $script:HAUTEUR = $script:hBadge + 4 }
    $script:posX = [int](($ecran.Width - $script:LARGEUR) / 2)
}
$script:liste = $suivies
Mise-En-Page

function Rect-Arrondi([single]$rx, [single]$ry, [single]$rw, [single]$rh, [single]$rr) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $dd = $rr * 2
    $p.AddArc($rx, $ry, $dd, $dd, 180, 90)
    $p.AddArc($rx + $rw - $dd, $ry, $dd, $dd, 270, 90)
    $p.AddArc($rx + $rw - $dd, $ry + $rh - $dd, $dd, $dd, 0, 90)
    $p.AddArc($rx, $ry + $rh - $dd, $dd, $dd, 90, 90)
    $p.CloseFigure()
    return $p
}

$script:rangs = @{}
function Rang-De($s) {
    $r = 4
    foreach ($c in $s.cles) {
        if ($script:rangs.ContainsKey($c) -and [int]$script:rangs[$c] -lt $r) { $r = [int]$script:rangs[$c] }
    }
    return $r
}

# deux lignes de texte dont l'ensemble est centre (horizontalement et verticalement) sur l'encre reelle
function Chemin-Texte([string]$txt, $police) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.FillMode = [System.Drawing.Drawing2D.FillMode]::Winding
    $o = New-Object System.Drawing.PointF ([single]0), ([single]0)
    $p.AddString($txt, $police.FontFamily, [int]$police.Style, [single]$police.Size, $o, [System.Drawing.StringFormat]::GenericTypographic)
    return $p
}
function Bloc-Texte($g, [string]$t1, $f1, $b1, [string]$t2, $f2, $b2, [single]$cx, [single]$cy, [single]$ecartV) {
    $p1 = Chemin-Texte $t1 $f1
    $p2 = Chemin-Texte $t2 $f2
    $r1 = $p1.GetBounds()
    $r2 = $p2.GetBounds()
    $haut = $cy - ($r1.Height + $ecartV + $r2.Height) / 2
    $m1 = New-Object System.Drawing.Drawing2D.Matrix
    $m1.Translate([single]($cx - ($r1.X + $r1.Width / 2)), [single]($haut - $r1.Y))
    $p1.Transform($m1)
    $m2 = New-Object System.Drawing.Drawing2D.Matrix
    $m2.Translate([single]($cx - ($r2.X + $r2.Width / 2)), [single]($haut + $r1.Height + $ecartV - $r2.Y))
    $p2.Transform($m2)
    $g.FillPath($b1, $p1)
    $g.FillPath($b2, $p2)
    $m1.Dispose(); $m2.Dispose(); $p1.Dispose(); $p2.Dispose()
}

function Dessiner-Compteur($g) {
    $tot = $script:liste.Count
    $ok = 0
    foreach ($e in $script:liste) { if ((Rang-De $e) -le $script:seuilCompteur) { $ok++ } }
    $pct = 0
    if ($tot -gt 0) { $pct = [Math]::Floor(100.0 * $ok / $tot) }
    $couleur = Couleur $couleurRang[[int]$script:seuilCompteur]
    $t = [single]$script:tBadge
    $cx = [single](2 + $script:wBadge / 2)
    $cy = [single](2 + $t / 2)
    $r = [single]($t / 2 - 3)
    $pts = New-Object 'System.Drawing.PointF[]' 6
    $pi2 = New-Object 'System.Drawing.PointF[]' 6
    $ri = [single]($r - $t * 0.075)
    for ($k = 0; $k -lt 6; $k++) {
        $a = ([Math]::PI / 180.0) * (-90 + 60 * $k)
        $pts[$k] = New-Object System.Drawing.PointF ([single]($cx + $r * [Math]::Cos($a))), ([single]($cy + $r * [Math]::Sin($a)))
        $pi2[$k] = New-Object System.Drawing.PointF ([single]($cx + $ri * [Math]::Cos($a))), ([single]($cy + $ri * [Math]::Sin($a)))
    }
    # anneau epais couleur de la medaille (assombri), fin liseret interieur plus clair, fond sombre
    $sombre = [System.Drawing.Color]::FromArgb(255, [int]($couleur.R * 0.62), [int]($couleur.G * 0.62), [int]($couleur.B * 0.55))
    $fond = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(150, 18, 20, 22))
    $anneau = New-Object System.Drawing.Pen ($sombre, [single]($t * 0.06))
    $anneau.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $liseret = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(200, $couleur.R, $couleur.G, $couleur.B), [single]1.5)
    $liseret.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $g.FillPolygon($fond, $pts)
    $g.DrawPolygon($anneau, $pts)
    $g.DrawPolygon($liseret, $pi2)
    $fmtC = New-Object System.Drawing.StringFormat ([System.Drawing.StringFormat]::GenericTypographic)
    $fmtC.Alignment = [System.Drawing.StringAlignment]::Center
    $blanc = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 245, 245, 245))
    $gris = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 200, 200, 200))
    $ombre = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(230, 0, 0, 0))
    $tp = [single]($t * 0.30)
    $tc = [single]($t * 0.17)
    $f1 = Nouvelle-Police $tp
    $f2 = Nouvelle-Police $tc
    $f3 = Nouvelle-Police ([single]$script:fLegende)
    $w = [single]$script:wBadge
    $x0 = [single]2
    Bloc-Texte $g ('' + $pct + '%') $f1 $blanc ('' + $ok + '/' + $tot) $f2 $gris $cx $cy ([single]($t * 0.07))
    $yl = [single]($cy + $t / 2 + 2 + $script:gapLeg)
    $g.DrawString($script:nomCompteur, $f3, $ombre, (New-Object System.Drawing.RectangleF ([single]3), ([single]($yl + 1)), $w, ([single]($script:fLegende + 6))), $fmtC)
    $g.DrawString($script:nomCompteur, $f3, $blanc, (New-Object System.Drawing.RectangleF $x0, $yl, $w, ([single]($script:fLegende + 6))), $fmtC)
    if ($script:modeChallenge) { Pastille-Challenge $g $cx ([single]($yl + $script:fLegende + 10)) $true }
    $f1.Dispose(); $f2.Dispose(); $f3.Dispose()
    $fond.Dispose(); $anneau.Dispose(); $liseret.Dispose(); $blanc.Dispose(); $gris.Dispose(); $ombre.Dispose(); $fmtC.Dispose()
}

# pastille "CHALLENGE" : $x = bord gauche (ou centre si $centre), $y = haut
function Pastille-Challenge($g, [single]$x, [single]$y, [bool]$centre) {
    $f = New-Object System.Drawing.StringFormat ([System.Drawing.StringFormat]::GenericTypographic)
    $f.Alignment = [System.Drawing.StringAlignment]::Center
    $pf0 = Nouvelle-Police 13
    $lt = $g.MeasureString((T 'chtag'), $pf0, 1000, $f).Width
    $pw = [single]($lt + 20)
    $px = $x
    if ($centre) { $px = [single]($x - $pw / 2) }
    $chp = Rect-Arrondi $px $y $pw ([single]18) 9
    $bp = New-Object System.Drawing.SolidBrush (Couleur '#ffc42e')
    $bt = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 25, 25, 25))
    $g.FillPath($bp, $chp)
    $zp = New-Object System.Drawing.RectangleF $px, ([single]($y + 1)), $pw, ([single]18)
    $g.DrawString((T 'chtag'), $pf0, $bt, $zp, $f)
    $chp.Dispose(); $bp.Dispose(); $bt.Dispose(); $pf0.Dispose(); $f.Dispose()
}

function Dessiner($g) {
    $g.Clear([System.Drawing.Color]::FromArgb(0, 0, 0, 0))
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
    $fmt = New-Object System.Drawing.StringFormat ([System.Drawing.StringFormat]::GenericTypographic)
    $fmt.Alignment = [System.Drawing.StringAlignment]::Center
    if ($script:afficheCompteur) { Dessiner-Compteur $g }
    if ($script:modeChallenge -and -not $script:afficheCompteur) {
        # a gauche des icones, centree verticalement sur elles
        $hIcones = $script:nLignes * $script:hautLigne - $ecart - $script:hautNom
        Pastille-Challenge $g ([single]2) ([single](2 + $hIcones / 2 - 9)) $false
    }
    $ordre = @()
    for ($r = 0; $r -lt $script:lignes.Count; $r++) {
        for ($c2 = 0; $c2 -lt $script:lignes[$r].Count; $c2++) { $ordre += ,@($script:lignes[$r][$c2], $r, $c2, $script:lignes[$r].Count) }
    }
    foreach ($o in $ordre) {
        $i = [int]$o[0]; $ligne = [int]$o[1]; $col = [int]$o[2]; $dansLigne = [int]$o[3]
        # chaque ligne est centree
        $decal = (($nCols - $dansLigne) * ($largT + $ecart)) / 2
        $x = [single](2 + $script:decX + $decal + $col * ($largT + $ecart))
        $y = [single](2 + $script:hautTag + $ligne * $script:hautLigne)
        $rang = Rang-De $script:liste[$i]
        $img = $null
        if ($images.ContainsKey($script:liste[$i].cle)) { $img = $images[$script:liste[$i].cle] }

        if ($img) {
            # juste l'icone, teintee a la couleur de la medaille
            $m = New-Object System.Drawing.Imaging.ColorMatrix
            if ($rang -le 3) {
                # la couleur metallique est appliquee plus bas, bande par bande
                $m.Matrix33 = [single]1.0
            } else {
                $m.Matrix00 = [single]0.55; $m.Matrix11 = [single]0.55; $m.Matrix22 = [single]0.55
                $m.Matrix33 = [single]0.40
            }
            if ($script:miseEnAvant -and $script:mode -ne 'reserve' -and $script:ensRes.Count -gt 0) {
                if ($script:ensRes.ContainsKey($script:liste[$i].cle)) {
                    # animal de la reserve sans medaille : meme rendu que le mode reserve choisie (gris estompe de base)
                } else {
                    # hors reserve : tres estompe
                    $m.Matrix33 = [single]($m.Matrix33 * 0.2)
                }
            }
            $m.Matrix44 = [single]1.0
            $marge = 0
            $dest = New-Object System.Drawing.Rectangle ([int]($x + $marge)), ([int]($y + $marge)), ([int]($largT - 2 * $marge)), ([int]($hautT - 2 * $marge))
            if ($rang -le 3) {
                # reflet metallique : l'icone est dessinee en bandes horizontales de couleurs differentes (clair, vif, sombre, reflet)
                $nb = 14
                for ($bd = 0; $bd -lt $nb; $bd++) {
                    $cb = Couleur-Degrade $rang (($bd + 0.5) / $nb)
                    $m.Matrix00 = [single]($cb.R / 255.0); $m.Matrix11 = [single]($cb.G / 255.0); $m.Matrix22 = [single]($cb.B / 255.0)
                    $attr = New-Object System.Drawing.Imaging.ImageAttributes
                    $attr.SetColorMatrix($m)
                    $y0 = [int]($dest.Y + [Math]::Floor($dest.Height * $bd / $nb))
                    $y1 = [int]($dest.Y + [Math]::Floor($dest.Height * ($bd + 1) / $nb))
                    if ($bd -eq $nb - 1) { $y1 = $dest.Y + $dest.Height }
                    $g.SetClip((New-Object System.Drawing.Rectangle ([int]($dest.X - 4)), $y0, ([int]($dest.Width + 8)), ($y1 - $y0)))
                    $g.DrawImage($img, $dest, 0, 0, [int]$img.Width, [int]$img.Height, [System.Drawing.GraphicsUnit]::Pixel, $attr)
                    $g.ResetClip()
                    $attr.Dispose()
                }
            } else {
                $attr = New-Object System.Drawing.Imaging.ImageAttributes
                $attr.SetColorMatrix($m)
                $g.DrawImage($img, $dest, 0, 0, [int]$img.Width, [int]$img.Height, [System.Drawing.GraphicsUnit]::Pixel, $attr)
                $attr.Dispose()
            }
            $montrerNom = $script:afficheNoms
            if ($montrerNom -and $script:nomsReserve -and $script:mode -ne 'reserve' -and $script:ensRes.Count -gt 0 -and -not $script:ensRes.ContainsKey($script:liste[$i].cle)) { $montrerNom = $false }
            if ($montrerNom) {
                $fn = New-Object System.Drawing.StringFormat
                $fn.Alignment = [System.Drawing.StringAlignment]::Center
                $fn.Trimming = [System.Drawing.StringTrimming]::EllipsisWord
                $tn = [int][Math]::Max(8, [Math]::Min(11, $largT / 5))
                $pn = Nouvelle-Police $tn
                $zone = New-Object System.Drawing.RectangleF ([single]($x - $ecart / 2)), ([single]($y + $hautT + 1)), ([single]($largT + $ecart)), ([single]$script:hautNom)
                $zoneO = New-Object System.Drawing.RectangleF ([single]($x - $ecart / 2 + 1)), ([single]($y + $hautT + 2)), ([single]($largT + $ecart)), ([single]$script:hautNom)
                $bO = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(230, 0, 0, 0))
                $bT = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 235, 235, 235))
                $g.DrawString($script:liste[$i].nom, $pn, $bO, $zoneO, $fn)
                $g.DrawString($script:liste[$i].nom, $pn, $bT, $zone, $fn)
                $pn.Dispose(); $bO.Dispose(); $bT.Dispose(); $fn.Dispose()
            }
            continue
        }

        # pas d'icone : pastille avec le nom
        if ($rang -le 3) {
            $fond = New-Object System.Drawing.SolidBrush (Couleur $couleurRang[$rang])
            $texte = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 20, 22, 24))
        } else {
            $fond = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(170, 17, 19, 20))
            $texte = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 150, 150, 150))
        }
        $chemin = Rect-Arrondi $x $y $largT $hautT 4
        $g.FillPath($fond, $chemin)
        $chemin.Dispose()
        $taille = 14
        $pf = Nouvelle-Police $taille
        while ($taille -gt 8 -and $g.MeasureString($script:liste[$i].nom, $pf, 1000, $fmt).Width -gt ($largT - 6)) {
            $pf.Dispose(); $taille = $taille - 1; $pf = Nouvelle-Police $taille
        }
        $g.DrawString($script:liste[$i].nom, $pf, $texte, (New-Object System.Drawing.RectangleF $x, ([single]($y + ($hautT - $taille) / 2 - 1)), ([single]$largT), ([single]$hautT)), $fmt)
        $pf.Dispose(); $fond.Dispose(); $texte.Dispose()
    }
}

$form = New-Object OverlayForm
$form.FormBorderStyle = 'None'
$form.ShowInTaskbar = $false
$form.StartPosition = 'Manual'
$form.Location = New-Object System.Drawing.Point $posX, $posY
$form.Size = New-Object System.Drawing.Size $LARGEUR, $HAUTEUR
$form.TopMost = $true
$form.Show()
$hwnd = $form.Handle

function Rendre {
    $bmp = New-Object System.Drawing.Bitmap $LARGEUR, $HAUTEUR, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try { Dessiner $g } catch { Write-Host ('Erreur de dessin : ' + $_) } finally { $g.Dispose() }
    $code = [Layered]::Render($hwnd, $bmp, $posX, $posY)
    if ($code -ne 0) { Write-Host ('Affichage impossible (code Windows ' + $code + ')') }
    $bmp.Dispose()
}

# ---------------------------------------------------------------- Boucle
$chemin = Trouver-Sauvegarde
if (-not $chemin) {
    Write-Host 'Sauvegarde introuvable (Documents\Avalanche Studios\COTW\Saves\...\hunting_log_adf).'
    Write-Host 'Indique son chemin avec "fichier" dans suivi.json.'
    Rendre
} else {
    Write-Host ('Sauvegarde lue : ' + $chemin)
}
$script:derniereMaj = [DateTime]::MinValue
$script:derniereTaille = -1
$script:erreurVue = ''
$script:premiere = $true

# trophees valides a l'ecran de recolte (lus par potentiel.ps1 dans recolte.txt : stamp|espece|rang|score)
$fichierRecolte = Join-Path $dossier 'recolte.txt'
$fichierEcranRec = Join-Path $dossier 'recolte_ecran.txt'
$script:recoltes = @()
$script:recoltesMaj = [DateTime]::MinValue
$script:recoltesTaille = -1
function Lire-Recoltes {
    if (-not (Test-Path $fichierRecolte)) {
        if ($script:recoltes.Count -gt 0) { $script:recoltes = @(); return $true }
        return $false
    }
    $inf = Get-Item $fichierRecolte
    if ($inf.LastWriteTimeUtc -eq $script:recoltesMaj -and $inf.Length -eq $script:recoltesTaille) { return $false }
    $premiereLecture = ($script:recoltesTaille -eq -1)
    $script:recoltesMaj = $inf.LastWriteTimeUtc; $script:recoltesTaille = $inf.Length
    $liste = @()
    foreach ($l in @(Get-Content $fichierRecolte -ErrorAction Stop)) {
        $p = ([string]$l).Split('|')
        if ($p.Count -lt 3) { continue }
        $rk = 4
        if (-not [int]::TryParse($p[2], [ref]$rk)) { continue }
        $sr = [int64]0; [void][int64]::TryParse($p[0], [ref]$sr)
        $liste += @{ espece = $p[1]; rang = $rk; stamp = $sr }
    }
    $nouveaux = $liste.Count - $script:recoltes.Count
    $script:recoltes = $liste
    if ($nouveaux -gt 0 -and $liste.Count -gt 0 -and -not $premiereLecture) {
        $d = $liste[$liste.Count - 1]
        Write-Host ('Trophee valide : ' + $d.espece + ' (' + $nomRang[[int]$d.rang] + ')')
    }
    return $true
}

# reglages manuels du challenge (challenge_manuel.txt : cle|rang|stamp|journal) : point de depart de l'espece,
# les trophees valides apres le reglage (ou une progression du journal) l'ameliorent ensuite
$fichierManuel = Join-Path $dossier 'challenge_manuel.txt'
$script:manuel = @{}
if (Test-Path $fichierManuel) {
    try {
        foreach ($l in @(Get-Content $fichierManuel)) {
            $pm = ([string]$l).Split('|')
            $rm = 4
            if ($pm.Count -lt 2 -or -not [int]::TryParse($pm[1], [ref]$rm)) { continue }
            $sm = [int64]0; $jm = 4
            if ($pm.Count -ge 3) { [void][int64]::TryParse($pm[2], [ref]$sm) }
            if ($pm.Count -ge 4) { [void][int]::TryParse($pm[3], [ref]$jm) }
            $script:manuel[$pm[0]] = @{ rang = $rm; stamp = $sm; jref = $jm }
        }
    } catch { Write-Host 'challenge_manuel.txt illisible : ignore.' }
}
function Sauver-Manuel {
    $lm = @()
    foreach ($k in $script:manuel.Keys) { $lm += ($k + '|' + $script:manuel[$k].rang + '|' + $script:manuel[$k].stamp + '|' + $script:manuel[$k].jref) }
    try { Set-Content -Path $fichierManuel -Value $lm -Encoding ASCII } catch { Write-Host ('Sauvegarde manuelle impossible : ' + $_) }
}

# rangs a afficher : en mode challenge, seuls comptent les trophees absents de l'etat de depart
# + ceux valides a l'ecran de recolte (vraie medaille, tir rate compris)
function Rangs-Effectifs($brut) {
    $res = Rangs-Journal $brut
    if (-not $script:modeChallenge -or ($script:recoltes.Count -eq 0 -and $script:manuel.Count -eq 0)) { return $res }
    $fus = @{}
    foreach ($k in $res.Keys) { $fus[$k] = $res[$k] }
    foreach ($s in $suivies) {
        $best = 4
        foreach ($r in $script:recoltes) {
            if (($s.ocr -contains $r.espece) -and [int]$r.rang -lt $best) { $best = [int]$r.rang }
        }
        if ($best -le 3 -and (-not $fus.ContainsKey($s.cle) -or [int]$fus[$s.cle] -gt $best)) { $fus[$s.cle] = $best }
    }
    # reglage manuel : point de depart pour l'espece (y compris "rien"), ameliore ensuite par les
    # trophees valides depuis le reglage et par une progression du journal
    foreach ($s in $suivies) {
        if (-not $script:manuel.ContainsKey($s.cle)) { continue }
        $m = $script:manuel[$s.cle]
        $best = [int]$m.rang
        foreach ($r in $script:recoltes) {
            if (($s.ocr -contains $r.espece) -and [int64]$r.stamp -gt [int64]$m.stamp -and [int]$r.rang -lt $best) { $best = [int]$r.rang }
        }
        $jr = 4
        foreach ($c in $s.cles) { if ($res.ContainsKey($c) -and [int]$res[$c] -lt $jr) { $jr = [int]$res[$c] } }
        if ($jr -lt [int]$m.jref -and $jr -lt $best) { $best = $jr }
        foreach ($c in $s.cles) { if ($fus.ContainsKey($c)) { $fus.Remove($c) } }
        if ($best -le 3) { $fus[$s.cle] = $best }
    }
    return $fus
}
function Rangs-Journal($brut) {
    if (-not $script:modeChallenge -or $script:base.Count -eq 0) { return $brut }
    $res = @{}
    foreach ($key in $script:recs.Keys) {
        $cnt = @{}
        if ($script:base.ContainsKey($key)) { foreach ($x in $script:base[$key]) { if ($cnt.ContainsKey($x)) { $cnt[$x] = $cnt[$x] + 1 } else { $cnt[$x] = 1 } } }
        $meil = 4
        foreach ($x in $script:recs[$key]) {
            if ($cnt.ContainsKey($x) -and $cnt[$x] -gt 0) { $cnt[$x] = $cnt[$x] - 1; continue }
            $rk = [int]($x.Split('|')[1])
            if ($rk -le 4 -and $rk -lt $meil) { $meil = $rk }
        }
        if ($meil -le 3) { $res[$key] = $meil }
    }
    return $res
}

function Nouveau-Challenge {
    # les trophees valides a l'ecran de recolte repartent aussi de zero
    $script:recoltes = @()
    $script:manuel = @{}
    Sauver-Manuel
    try { if (Test-Path $fichierRecolte) { Set-Content -Path $fichierRecolte -Value '' -Encoding ASCII } } catch { }
    $script:recoltesMaj = [DateTime]::MinValue; $script:recoltesTaille = -1
    # l'etat actuel de la sauvegarde devient le point de depart
    $parts = @()
    foreach ($key in $script:recs.Keys) {
        $items = @(); foreach ($x in $script:recs[$key]) { $items += ('"' + $x + '"') }
        $parts += ('"' + $key + '":[' + ($items -join ',') + ']')
    }
    Set-Content -Path $fichierChallenge -Value ('{' + ($parts -join ',') + '}') -Encoding ASCII
    $script:base = @{}
    foreach ($key in $script:recs.Keys) { $script:base[$key] = @($script:recs[$key]) }
}

function Reappliquer-Rangs {
    if ($null -eq $script:brut) { return }
    $script:rangs = Rangs-Effectifs $script:brut
    Recalculer-Liste
    if ($script:montre) { Rendre }
}

function Actualiser {
    if (-not $chemin) { return }
    $info = Get-Item $chemin
    if ($info.LastWriteTimeUtc -eq $script:derniereMaj -and $info.Length -eq $script:derniereTaille) { return }
    $script:brut = Lire-Sauvegarde $chemin
    if ($script:modeChallenge -and $script:base.Count -eq 0) { Nouveau-Challenge }
    $nouveau = Rangs-Effectifs $script:brut
    $script:derniereMaj = $info.LastWriteTimeUtc
    $script:derniereTaille = $info.Length
    $change = $false
    foreach ($s in $suivies) {
        $anc = Rang-De $s
        $nou = 4
        foreach ($c in $s.cles) { if ($nouveau.ContainsKey($c) -and [int]$nouveau[$c] -lt $nou) { $nou = [int]$nouveau[$c] } }
        if ($nou -ne $anc) {
            $change = $true
            if (-not $script:premiere) { Write-Host ($s.nom + ' : ' + $nomRang[$nou]) }
        }
    }
    if ($script:premiere) {
        $nb = 0
        foreach ($s in $suivies) { foreach ($c in $s.cles) { if ($nouveau.ContainsKey($c) -and [int]$nouveau[$c] -le 3) { $nb = $nb + 1; break } } }
        Write-Host ($nb.ToString() + ' espece(s) avec une medaille sur ' + $suivies.Count + ' suivies.')
        # empreintes presentes dans la sauvegarde mais absentes de suivi.json
        $cles = @()
        foreach ($s in $suivies) { $cles += $s.cles }
        $inconnues = @()
        foreach ($k in $nouveau.Keys) { if ($cles -notcontains $k) { $inconnues += ('0x{0:x8}' -f [uint32]$k) } }
        if ($inconnues.Count -gt 0) { Write-Host ('Especes de ta sauvegarde absentes de suivi.json (empreintes) : ' + ($inconnues -join ', ')) }
        $change = $true
    }
    $script:rangs = $nouveau
    $script:premiere = $false
    if ($change) { Rendre }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    try {
        Actualiser
        $script:erreurVue = ''
    } catch {
        if ($script:erreurVue -ne [string]$_) {
            Write-Host ('Lecture de la sauvegarde impossible : ' + $_)
            $script:erreurVue = [string]$_
        }
    }
    if ($script:montre) { [void][Win32]::SetWindowPos($hwnd, [IntPtr]::new(-1), 0, 0, 0, 0, 0x53) }
})
try { Actualiser } catch { Write-Host ('Lecture de la sauvegarde impossible : ' + $_); Rendre }
$timer.Start()

# ---------------------------------------------------------------- Reserve en cours
# Pour chaque reserve visitee, suivi.json donne les animaux qui y vivent (lus dans les fichiers animal_population_N).
# La reserve en cours est celle dont le fichier animal_population_N a ete modifie en dernier par le jeu.
$nomsReserves = @{}
if ($conf.noms_reserves) {
    foreach ($p in $conf.noms_reserves.PSObject.Properties) { $nomsReserves[[string]$p.Name] = [string]$p.Value }
}
$reserves = @{}
if ($conf.reserves) {
    foreach ($p in $conf.reserves.PSObject.Properties) {
        $ic = @()
        foreach ($x in $p.Value.icones) { $ic += ([string]$x).ToLower() }
        $reserves[[string]$p.Name] = @{ nom = [string]$p.Value.nom; icones = $ic }
    }
}
# empreintes (population) -> icone, pour lire les fichiers animal_population_N directement
$hashPop = @{}
if ($conf.hashes_population) {
    foreach ($p in $conf.hashes_population.PSObject.Properties) {
        try { $hashPop[[string][Convert]::ToUInt32($p.Name.Replace('0x', ''), 16)] = [string]$p.Value } catch { }
    }
}
$script:fichiersPop = ''
$script:mode = $mode
$script:affiche = $affiche
$script:tailleIcone = $tailleIcone
$script:choixReserve = $choixReserve
$script:parClasse = $parClasse
$script:afficheNoms = $afficheNoms
$script:quitte = $false
$script:montre = $true
$nomProcessus = 'theHunter'
if ($conf.processus_jeu) { $nomProcessus = [string]$conf.processus_jeu }

# Lit un fichier animal_population_N : renvoie les icones des animaux presents dans la reserve (ou $null)
function Lire-Population([string]$fichier) {
    $fs = [System.IO.FileStream]::new($fichier, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $b = New-Object 'byte[]' $fs.Length
        $lu = 0
        while ($lu -lt $b.Length) {
            $n = $fs.Read($b, $lu, $b.Length - $lu)
            if ($n -le 0) { break }
            $lu += $n
        }
    } finally { $fs.Dispose() }
    $debut = -1
    for ($i = 16; $i -lt 64; $i++) {
        if ($b[$i] -eq 0x78 -and ($b[$i + 1] -eq 0x01 -or $b[$i + 1] -eq 0x9c -or $b[$i + 1] -eq 0xda)) { $debut = $i; break }
    }
    if ($debut -lt 0) { return $null }
    $ms = [System.IO.MemoryStream]::new($b, [int]($debut + 2), [int]($b.Length - $debut - 2))
    $ds = New-Object System.IO.Compression.DeflateStream($ms, [System.IO.Compression.CompressionMode]::Decompress)
    $sortie = New-Object System.IO.MemoryStream
    $ds.CopyTo($sortie)
    $d = $sortie.ToArray()
    $ds.Dispose(); $ms.Dispose(); $sortie.Dispose()
    # en-tete ADF : l'instance racine donne le debut des donnees ; ensuite la liste des populations (une par espece)
    $instOff = [BitConverter]::ToUInt32($d, 9 + 8)
    $base = 5 + [BitConverter]::ToUInt32($d, 5 + $instOff + 8)
    $cnt = [BitConverter]::ToUInt32($d, $base + 16)
    if ($cnt -lt 1 -or $cnt -gt 60) { return $null }
    for ($st = 48; $st -le 200; $st += 8) {
        if (($base + 48 + $st * ($cnt - 1) + 4) -gt $d.Length) { continue }
        $ok = $true
        $hs = @()
        for ($k = 0; $k -lt $cnt; $k++) {
            $hs += [BitConverter]::ToUInt32($d, $base + 48 + $st * $k)
            if ($k -gt 0 -and $hs[$k] -le $hs[$k - 1]) { $ok = $false; break }
        }
        if ($ok -and $hs[0] -gt 0) {
            $res = @()
            foreach ($h in $hs) { if ($hashPop.ContainsKey([string]$h)) { $res += $hashPop[[string]$h] } }
            return ($res | Select-Object -Unique)
        }
    }
    return $null
}

# Relit les fichiers de population quand il y en a de nouveaux (une reserve visitee pour la premiere fois s'ajoute seule)
function Rafraichir-Reserves {
    if (-not $chemin) { return $false }
    $dir = Split-Path -Parent $chemin
    $fich = @(Get-ChildItem $dir -Filter 'animal_population_*' -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -gt 3000 })
    $cle = ($fich | Sort-Object Name | ForEach-Object { $_.Name }) -join ','
    if ($cle -eq $script:fichiersPop) { return $false }
    $script:fichiersPop = $cle
    foreach ($f in $fich) {
        $id = ($f.Name -replace '\D', '')
        try {
            $ic = Lire-Population $f.FullName
            if ($ic -and @($ic).Count -gt 0) {
                $nom = (T 'resno') + $id
                if ($reserves.ContainsKey($id)) { $nom = $reserves[$id].nom }
                if ($nomsReserves.ContainsKey($id)) { $nom = $nomsReserves[$id] }
                $reserves[$id] = @{ nom = $nom; icones = @($ic) }
            }
        } catch { Write-Host ('Population illisible (' + $f.Name + ') : ' + $_) }
    }
    return $true
}

function Reconstruire-Combo {
    $script:maj = $true
    $cbRes.Items.Clear()
    $script:idsCombo = @()
    foreach ($k in ($reserves.Keys | Sort-Object { [int]$_ })) {
        [void]$cbRes.Items.Add($reserves[$k].nom)
        $script:idsCombo += $k
    }
    if ($script:idsCombo.Count -gt 0) {
        $ix = [Array]::IndexOf($script:idsCombo, $script:choixReserve)
        if ($ix -lt 0) { $ix = 0 }
        $script:choixReserve = [string]$script:idsCombo[$ix]
        $cbRes.SelectedIndex = $ix
    }
    $script:maj = $false
}

function Recalculer-Liste {
    $script:liste = $suivies
    if ($script:parClasse) { $script:liste = @($suivies | Sort-Object @{ Expression = { $_.classe } }, @{ Expression = { $_.nom } }) }
    $rid = $script:choixReserve
    $script:nomCompteur = T 'toutani'
    $script:ensRes = @{}
    if ($rid -and $reserves.ContainsKey($rid)) {
        if (($script:mode -eq 'reserve' -or $script:miseEnAvant) -and $reserves[$rid].nom) { $script:nomCompteur = ([string]$reserves[$rid].nom).ToUpper() }
        $ic0 = $reserves[$rid].icones
        foreach ($s0 in $suivies) {
            $k0 = $s0.pop; if (-not $k0) { $k0 = $s0.icone }
            if ($k0 -and ($ic0 -contains $k0.ToLower())) { $script:ensRes[$s0.cle] = $true }
        }
    }
    if ($script:mode -eq 'reserve' -and $rid -and $reserves.ContainsKey($rid)) {
        $ic = $reserves[$rid].icones
        $f = @($script:liste | Where-Object { $k = $_.pop; if (-not $k) { $k = $_.icone }; $k -and ($ic -contains $k.ToLower()) })
        if ($f.Count -gt 0) { $script:liste = $f }
    }
    Remplir-Manuel
    Mise-En-Page
    $form.Size = New-Object System.Drawing.Size $script:LARGEUR, $script:HAUTEUR
}

# liste de l'ajout manuel : les especes de la reserve choisie (toutes si la reserve est inconnue)
function Remplir-Manuel {
    if ($null -eq $cbMan) { return }
    $cleSel = ''
    if ($cbMan.SelectedIndex -ge 0 -and $cbMan.SelectedIndex -lt $script:listeManuel.Count) { $cleSel = [string]$script:listeManuel[$cbMan.SelectedIndex].cle }
    $lm = @($suivies | Sort-Object { $_.nom })
    if ($script:ensRes.Count -gt 0) { $lm = @($lm | Where-Object { $script:ensRes.ContainsKey($_.cle) }) }
    $script:listeManuel = $lm
    $cbMan.Items.Clear()
    foreach ($sm in $lm) { [void]$cbMan.Items.Add($sm.nom) }
    for ($im = 0; $im -lt $lm.Count; $im++) { if ([string]$lm[$im].cle -eq $cleSel) { $cbMan.SelectedIndex = $im; break } }
}

# vrai si la fenetre au premier plan est celle du jeu (ou le panneau de ce logiciel)
function Jeu-Au-Premier-Plan {
    $h = [Win32]::GetForegroundWindow()
    if ($h -eq [IntPtr]::Zero) { return $false }
    [uint32]$pid2 = 0
    [void][Win32]::GetWindowThreadProcessId($h, [ref]$pid2)
    if ($pid2 -eq $PID) { return $true }
    try {
        $p = Get-Process -Id $pid2 -ErrorAction Stop
        return ($p.ProcessName -like ($nomProcessus + '*'))
    } catch { return $false }
}
# vrai quand potentiel.ps1 signale l'ecran de recolte (la bande est cachee : elle recouvre le nom de l'espece)
function Ecran-Recolte-Ouvert {
    try {
        if (-not (Test-Path $fichierEcranRec)) { return $false }
        $inf = Get-Item $fichierEcranRec
        if (((Get-Date) - $inf.LastWriteTime).TotalSeconds -gt 20) { return $false }
        return ((Get-Content $fichierEcranRec -Raw).Trim() -eq '1')
    } catch { return $false }
}
# vrai quand potentiel.ps1 voit le menu pause du jeu (carte, inventaire...) : il rafraichit le fichier toutes les 3 s
$fichierPause = Join-Path $dossier 'pause_ecran.txt'
function Pause-Ouverte {
    try {
        if (-not (Test-Path $fichierPause)) { return $false }
        $inf = Get-Item $fichierPause
        if (((Get-Date) - $inf.LastWriteTime).TotalSeconds -gt 6) { return $false }
        return ((Get-Content $fichierPause -Raw).Trim() -eq '1')
    } catch { return $false }
}
# Fermeture rapide du menu pause : l'OCR de potentiel.ps1 met parfois plus d'une seconde a s'en apercevoir.
# Quand il confirme la pause, on memorise une miniature de la liste du menu (a gauche) ; si elle change d'un coup
# (le menu est ferme, on voit la scene du jeu), on considere la pause finie sans attendre l'OCR.
$script:refPause = $null; $script:pauseFerme = $false; $script:tChangePause = $null
$script:erreurMini = $false
function Lire-Miniature-Pause {
    $petit = New-Object System.Drawing.Bitmap 18, 28
    try {
        $src = New-Object System.Drawing.Bitmap ([int][Math]::Round(180 * $script:facteurEcran)), ([int][Math]::Round(280 * $script:facteurEcran))
        try {
            $g = [System.Drawing.Graphics]::FromImage($src)
            try { $g.CopyFromScreen([int][Math]::Round(40 * $script:facteurEcran), [int][Math]::Round(270 * $script:facteurEcran), 0, 0, $src.Size) } finally { $g.Dispose() }
            $g2 = [System.Drawing.Graphics]::FromImage($petit)
            try {
                $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $g2.DrawImage($src, 0, 0, 18, 28)
            } finally { $g2.Dispose() }
        } finally { $src.Dispose() }
        $v = New-Object 'int[]' 504
        $i = 0
        for ($y = 0; $y -lt 28; $y++) { for ($x = 0; $x -lt 18; $x++) { $c = $petit.GetPixel($x, $y); $v[$i] = [int](($c.R + $c.G + $c.B) / 3); $i++ } }
        return ,$v
    } finally { $petit.Dispose() }
}
function Pause-Rapide {
    if (-not (Pause-Ouverte)) { $script:refPause = $null; $script:pauseFerme = $false; $script:tChangePause = $null; return $false }
    try { $cur = Lire-Miniature-Pause } catch {
        if (-not $script:erreurMini) { $script:erreurMini = $true; Journal ('pause : miniature illisible : ' + $_) }
        return $true
    }
    if ($null -eq $script:refPause) { $script:refPause = $cur; $script:pauseFerme = $false; Journal 'pause : miniature de reference prise'; return $true }
    $d = 0
    for ($i = 0; $i -lt 504; $i++) { $d += [Math]::Abs($cur[$i] - $script:refPause[$i]) }
    $d = $d / 504
    if ($d -gt 10) {
        if (-not $script:pauseFerme) { $script:pauseFerme = $true; $script:tChangePause = Get-Date; Journal ('pause : liste du menu changee (' + [int]$d + ')') }
        elseif (((Get-Date) - $script:tChangePause).TotalSeconds -ge 3) {
            # 3 s apres le changement l'OCR dit toujours "pause" : c'etait un autre ecran du menu, la pause est donc ouverte
            # (avant ce delai il peut s'agir d'une lecture en retard, qui ne doit pas rouvrir le panneau)
            $script:refPause = $cur; $script:pauseFerme = $false
        }
    } else { $script:pauseFerme = $false }
    return (-not $script:pauseFerme)
}
function Doit-Montrer {
    if (-not $script:affiche) { return $false }
    if (Ecran-Recolte-Ouvert) { return $false }
    return (Jeu-Au-Premier-Plan)
}
function Appliquer-Affichage {
    $script:montre = Doit-Montrer
    if ($script:montre) {
        [void][Win32]::ShowWindow($hwnd, 4)
        Rendre
        [void][Win32]::SetWindowPos($hwnd, [IntPtr]::new(-1), 0, 0, 0, 0, 0x53)
    } else {
        [void][Win32]::ShowWindow($hwnd, 0)
    }
    Sauver-Reglages
}

# ---------------------------------------------------------------- Panneau de reglages (fenetre a part)
# couleurs relevees sur les fiches du jeu : fond presque noir, bandeaux orange, texte blanc
$cFond = [System.Drawing.Color]::FromArgb(17, 19, 20)
$cPage = [System.Drawing.Color]::FromArgb(27, 29, 30)
$cTexte = [System.Drawing.Color]::FromArgb(242, 242, 242)
$cDiscret = [System.Drawing.Color]::FromArgb(150, 150, 150)
$cAccent = [System.Drawing.Color]::FromArgb(245, 140, 0)
$cBouton = [System.Drawing.Color]::FromArgb(44, 46, 47)
# police des titres : Segoe UI (nette ; les polices condensees sortent floues dans les fenetres Windows)
$policeTitre = New-Object System.Drawing.Font('Segoe UI Semibold', 10)

$panneau = New-Object System.Windows.Forms.Form
$panneau.Text = T 'titre'
try { $icoFic = Join-Path $dossier 'cotw.ico'; if (Test-Path $icoFic) { $panneau.Icon = New-Object System.Drawing.Icon $icoFic } } catch { }
$panneau.FormBorderStyle = 'FixedSingle'
$panneau.MaximizeBox = $false
$panneau.StartPosition = 'Manual'
$zonePrincipale = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
# au centre de l'ecran : le menu du jeu est a gauche, les infos sur les bords
$panneau.Location = New-Object System.Drawing.Point ($zonePrincipale.X + [int](($zonePrincipale.Width - 380) / 2)), ($zonePrincipale.Y + [int](($zonePrincipale.Height - 460) / 2))
$panneau.ClientSize = New-Object System.Drawing.Size 380, 436
$panneau.BackColor = $cFond
$panneau.ForeColor = $cTexte
$panneau.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$panneau.TopMost = $true
$panneau.ShowInTaskbar = $true
# barre de titre aux couleurs du jeu (Windows 11) : bandeau orange, texte blanc, coins droits ; ignore sur les anciennes versions de Windows
function Colorer-Titre {
    try {
        $h = $panneau.Handle
        $sombre = 1; $orange = 245 + 140 * 256; $blanc = 16777215
        [void][Win32]::DwmSetWindowAttribute($h, 20, [ref]$sombre, 4)
        [void][Win32]::DwmSetWindowAttribute($h, 35, [ref]$orange, 4)
        [void][Win32]::DwmSetWindowAttribute($h, 36, [ref]$blanc, 4)
        [void][Win32]::DwmSetWindowAttribute($h, 34, [ref]$orange, 4)
        $droit = 1
        [void][Win32]::DwmSetWindowAttribute($h, 33, [ref]$droit, 4)
    } catch { }
}
$panneau.Add_HandleCreated({ Colorer-Titre })
$script:maj = $false

# aides de construction
# reduit la police d'un texte trop long pour tenir dans son controle (francais ou anglais)
$script:policesBase = @{}
function Ajuster-Police($ctl) {
    if ($ctl -isnot [System.Windows.Forms.Label] -and $ctl -isnot [System.Windows.Forms.CheckBox] -and $ctl -isnot [System.Windows.Forms.RadioButton] -and $ctl -isnot [System.Windows.Forms.Button]) { return }
    $texte = $ctl.Text
    if (-not $texte) { return }
    if ($ctl -is [System.Windows.Forms.Label] -and $ctl.Height -gt 30) { return }
    $cle = $ctl.GetHashCode()
    if (-not $script:policesBase.ContainsKey($cle)) { $script:policesBase[$cle] = $ctl.Font }
    $base = $script:policesBase[$cle]
    $marge = 4
    if ($ctl -is [System.Windows.Forms.CheckBox] -or $ctl -is [System.Windows.Forms.RadioButton]) { $marge = 24 }
    elseif ($ctl -is [System.Windows.Forms.Button]) { $marge = 14 }
    $dispo = $ctl.Width - $marge
    $f = $base
    $t = $base.Size
    while ($t -gt 7 -and [System.Windows.Forms.TextRenderer]::MeasureText($texte, $f).Width -gt $dispo) {
        $t = $t - 0.5
        $f = New-Object System.Drawing.Font($base.FontFamily, [single]$t, $base.Style)
    }
    if ($ctl.Font -ne $f) { $ctl.Font = $f }
}
function Ajuster-Panneau {
    foreach ($c in $panneau.Controls) {
        Ajuster-Police $c
        if ($c -is [System.Windows.Forms.Panel]) { foreach ($cc in $c.Controls) { Ajuster-Police $cc } }
    }
}
function Nouvelle-Page {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point 10, 42
    $p.Size = New-Object System.Drawing.Size 360, 336
    $p.BackColor = $cPage
    $p.Visible = $false
    $panneau.Controls.Add($p)
    return $p
}
function Poser($page, $ctl, [int]$x, [int]$y, [int]$w, [int]$h) {
    $ctl.Location = New-Object System.Drawing.Point $x, $y
    $ctl.Size = New-Object System.Drawing.Size $w, $h
    $ctl.BackColor = $cPage
    $ctl.ForeColor = $cTexte
    $page.Controls.Add($ctl)
}
function Nouvelle-Case($page, [string]$texte, [int]$y, [bool]$etat) {
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $texte
    $c.Checked = $etat
    Poser $page $c 14 $y 332 24
    return $c
}
function Nouveau-Titre($page, [string]$texte, [int]$y) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $texte
    $l.Font = $policeTitre
    $l.Text = ' ' + $texte.ToUpper()
    $l.TextAlign = 'MiddleLeft'
    Poser $page $l 14 $y 332 22
    # bandeau orange avec texte blanc, comme les fiches du jeu
    $l.BackColor = $cAccent
    $l.ForeColor = [System.Drawing.Color]::White
    return $l
}
function Style-Liste($cb) {
    $cb.DropDownStyle = 'DropDownList'
    $cb.FlatStyle = 'Flat'
    $cb.BackColor = $cBouton
    $cb.ForeColor = $cTexte
}
function Style-Bouton($b) {
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderColor = $cAccent
    $b.FlatAppearance.MouseOverBackColor = $cAccent
    $b.BackColor = $cBouton
    $b.ForeColor = $cTexte
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
}

$pAffichage = Nouvelle-Page
$pReserve = Nouvelle-Page
$pCompteur = Nouvelle-Page
$pChallenge = Nouvelle-Page
$script:pages = @($pAffichage, $pReserve, $pCompteur, $pChallenge)
$script:onglets = @()
$nomsOnglets = @((T 'onglet1'), (T 'onglet2'), (T 'onglet3'), (T 'onglet4'))
for ($oi = 0; $oi -lt 4; $oi++) {
    $ob = New-Object System.Windows.Forms.Button
    $ob.Text = $nomsOnglets[$oi]
    $ob.Location = New-Object System.Drawing.Point (10 + $oi * 90), 10
    $ob.Size = New-Object System.Drawing.Size 90, 32
    $ob.FlatStyle = 'Flat'
    $ob.FlatAppearance.BorderSize = 0
    $ob.Font = $policeTitre
    $ob.TabStop = $false
    $ob.Tag = $oi
    $panneau.Controls.Add($ob)
    $script:onglets += $ob
}
function Choisir-Onglet([int]$n) {
    for ($j = 0; $j -lt 4; $j++) {
        $script:pages[$j].Visible = ($j -eq $n)
        if ($j -eq $n) { $script:onglets[$j].BackColor = $cAccent; $script:onglets[$j].ForeColor = [System.Drawing.Color]::White }
        else { $script:onglets[$j].BackColor = $cFond; $script:onglets[$j].ForeColor = $cDiscret }
    }
}
foreach ($ob in $script:onglets) { $ob.Add_Click({ Choisir-Onglet ([int]$this.Tag) }) }

# --- Affichage
[void](Nouveau-Titre $pAffichage (T 'sSuivi') 12)
$cAff = Nouvelle-Case $pAffichage (T 'afficher') 34 $script:affiche
$cClasse = Nouvelle-Case $pAffichage (T 'classes') 60 $script:parClasse
$cNoms = Nouvelle-Case $pAffichage (T 'noms') 86 $script:afficheNoms
$lT = New-Object System.Windows.Forms.Label
Poser $pAffichage $lT 14 124 332 20
$tb = New-Object System.Windows.Forms.TrackBar
$tb.Minimum = 24
$tb.Maximum = 100
$tb.TickFrequency = 8
$tb.SmallChange = 2
$tb.LargeChange = 8
$tb.Value = [Math]::Max(24, [Math]::Min(100, $script:tailleIcone))
Poser $pAffichage $tb 8 146 344 45
[void](Nouveau-Titre $pAffichage (T 'potentiel') 210)
$cPot = Nouvelle-Case $pAffichage (T 'barrepot') 232 $script:affichePotentiel

# --- Reserve
[void](Nouveau-Titre $pReserve (T 'sAnimaux') 12)
$rToutes = New-Object System.Windows.Forms.RadioButton
$rToutes.Text = T 'tous'
Poser $pReserve $rToutes 14 34 332 24
$cAvant = Nouvelle-Case $pReserve (T 'avant') 58 $script:miseEnAvant
$cNomsRes = Nouvelle-Case $pReserve (T 'nomsres') 82 $script:nomsReserve
$rRes = New-Object System.Windows.Forms.RadioButton
$rRes.Text = T 'seulres'
Poser $pReserve $rRes 14 110 332 24
$lRes = New-Object System.Windows.Forms.Label
Poser $pReserve $lRes 14 154 332 20
$lRes.ForeColor = $cAccent
$lRes.Font = New-Object System.Drawing.Font('Segoe UI', 8, [System.Drawing.FontStyle]::Bold)
$cbRes = New-Object System.Windows.Forms.ComboBox
Style-Liste $cbRes
Poser $pReserve $cbRes 14 176 332 26
$cbRes.BackColor = $cBouton
$script:idsCombo = @()

# --- Compteur
$cCompt = Nouvelle-Case $pCompteur (T 'compteur') 12 $script:afficheCompteur
$lSeuil = New-Object System.Windows.Forms.Label
$lSeuil.Text = T 'compter'
Poser $pCompteur $lSeuil 14 52 332 20
$cbSeuil = New-Object System.Windows.Forms.ComboBox
Style-Liste $cbSeuil
[void]$cbSeuil.Items.Add((T 'diamant'))
[void]$cbSeuil.Items.Add((T 'or'))
[void]$cbSeuil.Items.Add((T 'argent'))
[void]$cbSeuil.Items.Add((T 'bronze'))
$cbSeuil.SelectedIndex = [int]$script:seuilCompteur
Poser $pCompteur $cbSeuil 14 74 332 26
$cbSeuil.BackColor = $cBouton
$cCAuto = Nouvelle-Case $pCompteur (T 'cauto') 112 $script:compteurAuto
$lTC = New-Object System.Windows.Forms.Label
Poser $pCompteur $lTC 14 148 332 20
$tbC = New-Object System.Windows.Forms.TrackBar
$tbC.Minimum = 50
$tbC.Maximum = 200
$tbC.TickFrequency = 25
$tbC.SmallChange = 4
$tbC.LargeChange = 16
$tbC.Value = [Math]::Max(50, [Math]::Min(200, [int]$script:tailleCompteur))
Poser $pCompteur $tbC 8 170 344 45

# --- Challenge
$cChall = Nouvelle-Case $pChallenge (T 'challenge') 12 $script:modeChallenge
$bChall = New-Object System.Windows.Forms.Button
$bChall.Text = T 'nouveauch'
Style-Bouton $bChall
Poser $pChallenge $bChall 14 52 332 32
$bChall.BackColor = $cBouton

# --- ajout manuel d'un trophee (au cas ou la lecture de l'ecran de recolte rate)
[void](Nouveau-Titre $pChallenge (T 'manuel') 106)
$script:listeManuel = @()
$cbMan = New-Object System.Windows.Forms.ComboBox
Style-Liste $cbMan
Poser $pChallenge $cbMan 14 130 332 26
$cbMan.BackColor = $cBouton
$cbMan.MaxDropDownItems = 14
Remplir-Manuel
$cbRangMan = New-Object System.Windows.Forms.ComboBox
Style-Liste $cbRangMan
Poser $pChallenge $cbRangMan 14 162 160 26
$cbRangMan.BackColor = $cBouton
foreach ($k in 'rien', 'bronze', 'argent', 'or', 'diamant') { [void]$cbRangMan.Items.Add((T $k)) }
$cbRangMan.SelectedIndex = 0
$bAjout = New-Object System.Windows.Forms.Button
$bAjout.Text = T 'ajouter'
Style-Bouton $bAjout
Poser $pChallenge $bAjout 186 160 160 30
$bAjout.BackColor = $cBouton

# --- bas de fenetre
$bQuit = New-Object System.Windows.Forms.Button
$bQuit.Text = T 'quitter'
Style-Bouton $bQuit
$bQuit.Location = New-Object System.Drawing.Point 276, 392
$bQuit.Size = New-Object System.Drawing.Size 94, 32
$panneau.Controls.Add($bQuit)
$cbLang = New-Object System.Windows.Forms.ComboBox
Style-Liste $cbLang
[void]$cbLang.Items.Add('Français')
[void]$cbLang.Items.Add('English')
if ($script:langue -eq 'fr') { $cbLang.SelectedIndex = 0 } else { $cbLang.SelectedIndex = 1 }
$cbLang.Location = New-Object System.Drawing.Point 12, 394
$cbLang.Size = New-Object System.Drawing.Size 100, 26
$panneau.Controls.Add($cbLang)
$lBas = New-Object System.Windows.Forms.Label
$lBas.Text = T 'bas'
$lBas.ForeColor = $cDiscret
$lBas.Location = New-Object System.Drawing.Point 118, 390
$lBas.Size = New-Object System.Drawing.Size 154, 40
$lBas.AutoSize = $false
$panneau.Controls.Add($lBas)
Choisir-Onglet 0

function Synchroniser-Panneau {
    $script:maj = $true
    $cAff.Checked = $script:affiche
    $rToutes.Checked = ($script:mode -ne 'reserve')
    $rRes.Checked = ($script:mode -eq 'reserve')
    $cClasse.Checked = $script:parClasse
    $cNoms.Checked = $script:afficheNoms
    $cPot.Checked = $script:affichePotentiel
    $cCompt.Checked = $script:afficheCompteur
    $cAvant.Checked = $script:miseEnAvant
    $cNomsRes.Checked = $script:nomsReserve
    $cChall.Checked = $script:modeChallenge
    $bChall.Enabled = $script:modeChallenge
    $cbSeuil.Enabled = $script:afficheCompteur
    $tbC.Enabled = ($script:afficheCompteur -and -not $script:compteurAuto)
    $cCAuto.Checked = $script:compteurAuto
    $tcAff = [int]$script:tailleCompteur
    if ($script:compteurAuto -and $script:tBadge -gt 0) { $tcAff = [int]$script:tBadge }
    $lTC.Text = (T 'tcompteur') + $tcAff + ' px'
    if ($script:compteurAuto) { $lTC.Text = $lTC.Text + ' (auto)' }
    $vc = [Math]::Max(50, [Math]::Min(200, $tcAff))
    if ($tbC.Value -ne $vc) { $tbC.Value = $vc }
    if ($cbSeuil.SelectedIndex -ne [int]$script:seuilCompteur) { $cbSeuil.SelectedIndex = [int]$script:seuilCompteur }
    $cbRes.Enabled = $true
    if ($script:idsCombo.Count -gt 0) {
        $ix = [Array]::IndexOf($script:idsCombo, $script:choixReserve)
        if ($ix -lt 0) { $ix = 0 }
        if ($cbRes.SelectedIndex -ne $ix) { $cbRes.SelectedIndex = $ix }
    }
    $lRes.Text = T 'reschoisie'
    $lT.Text = (T 'tailleic') + $script:tailleIcone + ' px'
    if ($script:tailleEff -lt $script:tailleIcone) { $lT.Text = $lT.Text + ((T 'limitee') -f $script:tailleEff) }
    $v = [Math]::Max(24, [Math]::Min(100, $script:tailleIcone))
    if ($tb.Value -ne $v) { $tb.Value = $v }
    Ajuster-Panneau
    $script:maj = $false
}
function Changer-Mode([string]$m) {
    $script:mode = $m
    Recalculer-Liste
    Appliquer-Affichage
    Synchroniser-Panneau
}
function Changer-Taille([int]$t) {
    $t = [Math]::Max(24, [Math]::Min(100, $t))
    if ($t -eq $script:tailleIcone) { return }
    $script:tailleIcone = $t
    Recalculer-Liste
    Appliquer-Affichage
    Synchroniser-Panneau
}
function Changer-Affichage([bool]$a) {
    $script:affiche = $a
    Appliquer-Affichage
    Synchroniser-Panneau
}
function Quitter-Suivi {
    if ($script:quitte) { return }
    $script:quitte = $true
    $timer.Stop()
    $timerJeu.Stop()
    # ferme aussi l'overlay potentiel (lance sans fenetre par LancerTout.bat)
    try {
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*potentiel.ps1*' -and $_.ProcessId -ne $PID } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    } catch {}
    try { $boutonOpt.Close() } catch { }
    $panneau.Close()
    $form.Close()
    [System.Windows.Forms.Application]::Exit()
}

$cAff.Add_CheckedChanged({ if (-not $script:maj) { Changer-Affichage $cAff.Checked } })
$rToutes.Add_CheckedChanged({ if (-not $script:maj -and $rToutes.Checked) { Changer-Mode 'toutes' } })
$rRes.Add_CheckedChanged({ if (-not $script:maj -and $rRes.Checked) { Changer-Mode 'reserve' } })
$cCompt.Add_CheckedChanged({ if (-not $script:maj) { $script:afficheCompteur = $cCompt.Checked; Recalculer-Liste; Appliquer-Affichage; Synchroniser-Panneau } })
$cbSeuil.Add_SelectedIndexChanged({ if (-not $script:maj -and $cbSeuil.SelectedIndex -ge 0) { $script:seuilCompteur = $cbSeuil.SelectedIndex; Recalculer-Liste; Appliquer-Affichage } })
$tbC.Add_ValueChanged({ if (-not $script:maj) { $script:tailleCompteur = $tbC.Value; Recalculer-Liste; Appliquer-Affichage; Synchroniser-Panneau } })
$cAvant.Add_CheckedChanged({ if (-not $script:maj) { $script:miseEnAvant = $cAvant.Checked; Recalculer-Liste; Appliquer-Affichage } })
$cNomsRes.Add_CheckedChanged({ if (-not $script:maj) { $script:nomsReserve = $cNomsRes.Checked; Appliquer-Affichage } })
$cChall.Add_CheckedChanged({
    if ($script:maj) { return }
    $script:modeChallenge = $cChall.Checked
    if ($script:modeChallenge -and $script:base.Count -eq 0 -and $script:recs.Count -gt 0) { Nouveau-Challenge }
    Reappliquer-Rangs
    Appliquer-Affichage
    Synchroniser-Panneau
})
$bChall.Add_Click({
    $rep = [System.Windows.Forms.MessageBox]::Show((T 'confirm'), (T 'confirmt'), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($rep -eq [System.Windows.Forms.DialogResult]::Yes) {
        Nouveau-Challenge
        Reappliquer-Rangs
        Appliquer-Affichage
    }
})
$bAjout.Add_Click({
    if ($cbMan.SelectedIndex -lt 0 -or $cbRangMan.SelectedIndex -lt 0) { return }
    $sel = $script:listeManuel[$cbMan.SelectedIndex]
    $rkm = 4 - $cbRangMan.SelectedIndex
    $jref = 4
    if ($null -ne $script:brut) {
        $jj = Rangs-Journal $script:brut
        foreach ($c in $sel.cles) { if ($jj.ContainsKey($c) -and [int]$jj[$c] -lt $jref) { $jref = [int]$jj[$c] } }
    }
    $script:manuel[[string]$sel.cle] = @{ rang = $rkm; stamp = [int64](Get-Date -Format 'yyyyMMddHHmmss'); jref = $jref }
    Sauver-Manuel
    Reappliquer-Rangs
    Write-Host ('Reglage manuel : ' + $sel.nom + ' = ' + $nomRang[$rkm])
})
# en choisissant une espece, la liste des medailles montre son reglage manuel actuel
$cbMan.Add_SelectedIndexChanged({
    if ($cbMan.SelectedIndex -lt 0) { return }
    $cm = [string]$script:listeManuel[$cbMan.SelectedIndex].cle
    $ixr = 0
    if ($script:manuel.ContainsKey($cm)) { $ixr = 4 - [int]$script:manuel[$cm].rang }
    $cbRangMan.SelectedIndex = $ixr
})
$cCAuto.Add_CheckedChanged({ if (-not $script:maj) { $script:compteurAuto = $cCAuto.Checked; Recalculer-Liste; Appliquer-Affichage; Synchroniser-Panneau } })
$cbLang.Add_SelectedIndexChanged({
    if ($script:maj) { return }
    $nl = 'fr'; if ($cbLang.SelectedIndex -eq 1) { $nl = 'en' }
    if ($nl -ne $script:langue) {
        $script:langue = $nl
        Sauver-Reglages
        $lBas.Text = (T 'redem')
    }
})
$cPot.Add_CheckedChanged({ if (-not $script:maj) { $script:affichePotentiel = $cPot.Checked; Sauver-Reglages } })
$cNoms.Add_CheckedChanged({ if (-not $script:maj) { $script:afficheNoms = $cNoms.Checked; Recalculer-Liste; Appliquer-Affichage; Synchroniser-Panneau } })
$cClasse.Add_CheckedChanged({ if (-not $script:maj) { $script:parClasse = $cClasse.Checked; Recalculer-Liste; Appliquer-Affichage; Synchroniser-Panneau } })
$cbRes.Add_SelectedIndexChanged({
    if (-not $script:maj -and $cbRes.SelectedIndex -ge 0) {
        $script:choixReserve = [string]$script:idsCombo[$cbRes.SelectedIndex]
        Recalculer-Liste
        Appliquer-Affichage
    }
})
$tb.Add_ValueChanged({ if (-not $script:maj) { Changer-Taille $tb.Value } })
$bQuit.Add_Click({ Quitter-Suivi })
$panneau.Add_FormClosing({
    param($sender, $ev)
    # la croix range le panneau (il se rouvre avec le bouton en jeu) ; Quitter arrete le suivi
    if ($ev.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) { $ev.Cancel = $true; $script:panneauOuvert = $false; $script:panneauAffiche = $false; $panneau.Hide() }
})
$panneau.Add_FormClosed({ Quitter-Suivi })

# ---------------------------------------------------------------- Bouton "Options" (menu pause du jeu)
# Un petit bouton apparait quand le jeu est au premier plan avec son menu pause ouvert (carte, inventaire...) :
# il ouvre ou ferme le panneau de reglages, pour jouer avec un seul ecran.
$boutonOpt = New-Object BoutonForm
$boutonOpt.FormBorderStyle = 'None'
$boutonOpt.StartPosition = 'Manual'
$boutonOpt.ShowInTaskbar = $false
$boutonOpt.TopMost = $true
$boutonOpt.Size = New-Object System.Drawing.Size 64, 64
$ecranPrincipal = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$boutonOpt.Location = New-Object System.Drawing.Point ($ecranPrincipal.Left + 8), ($ecranPrincipal.Bottom - 64 - 8)
# icone du cerf elaphe (RedDeer.png), sur fond transparent (image PNG 64 x 64 integree)
$cerfPng = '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'
$flux = New-Object System.IO.MemoryStream (, [Convert]::FromBase64String($cerfPng))
$imgCerf = [System.Drawing.Image]::FromStream($flux)
$bmpBouton = New-Object System.Drawing.Bitmap 64, 64, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gb = [System.Drawing.Graphics]::FromImage($bmpBouton)
$gb.DrawImage($imgCerf, 0, 0, 64, 64)
$gb.Dispose()
# affichage normal une fois, dessin de l'image, puis on cache le bouton
$boutonOpt.Show()
$codeBtn = [Layered]::Render($boutonOpt.Handle, $bmpBouton, $boutonOpt.Location.X, $boutonOpt.Location.Y)
if ($codeBtn -ne 0) { Journal ('dessin du bouton : code ' + $codeBtn) }
[void][Win32]::ShowWindow($boutonOpt.Handle, 0)
$script:boutonVisible = $false
$script:panneauOuvert = $false
$script:panneauAffiche = $false
$script:dernierVuPan = [DateTime]::MinValue
$script:dernierBascule = [DateTime]::MinValue
function Basculer-Panneau {
    # un clic peut arriver par deux chemins (evenement et lecture directe) : un seul compte
    if (((Get-Date) - $script:dernierBascule).TotalMilliseconds -lt 600) { return }
    $script:dernierBascule = Get-Date
    try {
        if ($script:panneauOuvert -and $panneau.WindowState -eq 'Normal') { $script:panneauOuvert = $false; $script:panneauAffiche = $false; $panneau.Hide() }
        else { $script:panneauOuvert = $true; $script:panneauAffiche = $true; $script:dernierVuPan = Get-Date; $panneau.WindowState = 'Normal'; $panneau.Show(); $panneau.Activate() }
        Journal ('panneau ouvert = ' + $script:panneauOuvert)
    } catch { Journal ('Basculer-Panneau : ' + $_) }
}
$boutonOpt.Add_Click({ Journal 'clic sur le bouton'; Basculer-Panneau })
# lecture directe du clic gauche : le jeu capture parfois la souris et l'evenement n'arrive pas
$script:clicEnfonce = $false
$timerClic = New-Object System.Windows.Forms.Timer
$timerClic.Interval = 40
$timerClic.Add_Tick({
    try {
        $bas = (([Win32]::GetAsyncKeyState(0x01) -band 0x8000) -ne 0)
        if ($bas -and -not $script:clicEnfonce -and $script:boutonVisible) {
            $pos = [System.Windows.Forms.Cursor]::Position
            $dedans = $boutonOpt.Bounds.Contains($pos)
            Journal ('clic gauche en ' + $pos.X + ',' + $pos.Y + ' dedans=' + $dedans)
            if ($dedans) { Basculer-Panneau }
        }
        $script:clicEnfonce = $bas
    } catch { }
})
$timerClic.Start()
Journal 'bouton Options cree'

# ---------------------------------------------------------------- Demarrage
[void](Rafraichir-Reserves)
Reconstruire-Combo
Recalculer-Liste
Synchroniser-Panneau
Appliquer-Affichage
$timer.Add_Tick({
    try {
        if (-not $cbRes.DroppedDown) {
            $nouv = Rafraichir-Reserves
            if ($nouv) { Reconstruire-Combo }
            if ($nouv) { Synchroniser-Panneau }
        }
    } catch { Write-Host ('Reserve : ' + $_) }
})
$timerJeu = New-Object System.Windows.Forms.Timer
$timerJeu.Interval = 250
$timerJeu.Add_Tick({
    try { if ($script:modeChallenge -and (Lire-Recoltes)) { Reappliquer-Rangs } } catch { Write-Host ('Recoltes : ' + $_) }
    try {
        $doit = Doit-Montrer
        if ($doit -ne $script:montre) {
            $script:montre = $doit
            if ($doit) {
                [void][Win32]::ShowWindow($hwnd, 4)
                Rendre
                [void][Win32]::SetWindowPos($hwnd, [IntPtr]::new(-1), 0, 0, 0, 0, 0x53)
            } else {
                [void][Win32]::ShowWindow($hwnd, 0)
            }
        }
    } catch { }
    try {
        $pj = Jeu-Au-Premier-Plan; $pp = Pause-Rapide; $pr = Ecran-Recolte-Ouvert
        $etatJ = 'jeu=' + $pj + ' pause=' + $pp + ' recolte=' + $pr
        if ($etatJ -ne $script:etatJournal) { $script:etatJournal = $etatJ; Journal $etatJ }
        $vb = ($pj -and $pp -and -not $pr)
        # le jeu perd le focus une fraction de seconde quand on clique : on attend un peu avant de cacher le bouton
        if ($vb) { $script:dernierVu = Get-Date }
        # (delai seulement quand le jeu n'a plus le focus ; si la pause est finie et que le jeu est actif, on cache tout de suite)
        elseif ($script:boutonVisible -and -not $pj -and ((Get-Date) - $script:dernierVu).TotalMilliseconds -lt 700) { $vb = $true }
        if ($vb -ne $script:boutonVisible) {
            $script:boutonVisible = $vb
            if ($vb) { $okPos = [Win32]::SetWindowPos($boutonOpt.Handle, [IntPtr]::new(-1), 0, 0, 0, 0, 0x53); Journal ('bouton affiche (SetWindowPos=' + $okPos + ')') }
            else { [void][Win32]::ShowWindow($boutonOpt.Handle, 0); Journal 'bouton cache' }
        }
    } catch { Journal ('bouton : ' + $_) }
    # le panneau d'options n'est visible que sur l'ecran de pause (jeu au premier plan) ; il revient sans prendre le focus
    try {
        # visible seulement sur l'ecran de pause du jeu : il disparait des que l'on revient en jeu
        $pjp = (Jeu-Au-Premier-Plan) -and $pp
        if ($pjp) { $script:dernierVuPan = Get-Date }
        $voulu = ($script:panneauOuvert -and ($pjp -or ((Get-Date) - $script:dernierVuPan).TotalMilliseconds -lt 350))
        if ($voulu -and -not $script:panneauAffiche) {
            [void][Win32]::ShowWindow($panneau.Handle, 8)
            [void][Win32]::SetWindowPos($panneau.Handle, [IntPtr]::new(-1), 0, 0, 0, 0, 0x53)
            $script:panneauAffiche = $true
            Journal 'panneau montre'
        } elseif (-not $voulu -and $script:panneauAffiche) {
            $okH = [Win32]::ShowWindow($panneau.Handle, 0)
            $script:panneauAffiche = $false
            Journal ('panneau cache (ShowWindow=' + $okH + ' visible=' + $panneau.Visible + ')')
        }
    } catch { Journal ('panneau : ' + $_) }
})
$timerJeu.Start()
Write-Host 'Suivi lance : le panneau de reglages s''ouvre avec le bouton en jeu (menu pause).'
Write-Host 'Ferme cette fenetre ou clique sur Quitter pour l''arreter.'
[System.Windows.Forms.Application]::Run((New-Object System.Windows.Forms.ApplicationContext))
