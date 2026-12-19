# Overlay "potentiel" pour theHunter: Call of the Wild (Windows 10/11, rien a installer).
# Lit a l'ecran la fiche de l'animal repere aux jumelles (nom + plage de score)
# avec l'OCR integre a Windows et une lecture des chiffres par gabarits de formes, puis affiche un encadre par-dessus le jeu.
# Lit aussi l'ecran de recolte pour le mode challenge (medaille reelle du trophee valide).
# Ne touche ni au jeu ni a ses fichiers.
#
# Lance par COTW_Overlay.exe (avec suivi.ps1). Diagnostic des zones de lecture : powershell -File potentiel.ps1 -Calibrer

param([switch]$Calibrer)
$ErrorActionPreference = 'Stop'
$dossier = Split-Path -Parent $MyInvocation.MyCommand.Path

# ---------------------------------------------------------------- Reglages
# Zones de capture : gauche, haut, largeur, hauteur (pixels, ecran 1920x1080).
$cfg = @{
    zone_nom      = @(1476, 217, 230, 26)
    zone_score    = @(1716, 347, 91, 24)
    echelle       = 4
    opacite       = 200
    seuil_blanc   = 160
    overlay_pos   = @(1472, 405)
    intervalle_ms = 150
}
$fichierCfg = Join-Path $dossier 'config.json'
if (Test-Path $fichierCfg) {
    $c = Get-Content $fichierCfg -Raw | ConvertFrom-Json
    foreach ($p in $c.PSObject.Properties) { $cfg[$p.Name] = $p.Value }
}

# ---------------------------------------------------------------- Outils Windows
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -AssemblyName System.Runtime.WindowsRuntime
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32 {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int k);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    public static int Dist(string a, string b) {
        int[,] d = new int[a.Length + 1, b.Length + 1];
        for (int i = 0; i <= a.Length; i++) d[i, 0] = i;
        for (int j = 0; j <= b.Length; j++) d[0, j] = j;
        for (int i = 1; i <= a.Length; i++)
            for (int j = 1; j <= b.Length; j++) {
                int c = a[i - 1] == b[j - 1] ? 0 : 1;
                d[i, j] = Math.Min(Math.Min(d[i - 1, j] + 1, d[i, j - 1] + 1), d[i - 1, j - 1] + c);
            }
        return d[a.Length, b.Length];
    }
}
"@
# Fenetre a transparence par pixel : le fond de l'encadre est semi-transparent comme dans le jeu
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
public static class ImageTools {
    // Garde uniquement les pixels tres clairs (le texte blanc du jeu) : texte noir sur fond blanc
    public static Bitmap TexteClair(Bitmap src, int seuil) {
        int w = src.Width, h = src.Height;
        Bitmap dst = new Bitmap(w, h, PixelFormat.Format32bppArgb);
        BitmapData a = src.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        byte[] px = new byte[a.Stride * h];
        Marshal.Copy(a.Scan0, px, 0, px.Length);
        src.UnlockBits(a);
        for (int i = 0; i + 3 < px.Length; i += 4) {
            int m = Math.Min((int)px[i], Math.Min((int)px[i + 1], (int)px[i + 2]));
            byte v = (byte)(m >= seuil ? 0 : 255);
            px[i] = v; px[i + 1] = v; px[i + 2] = v; px[i + 3] = 255;
        }
        BitmapData b = dst.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        Marshal.Copy(px, 0, b.Scan0, px.Length);
        dst.UnlockBits(b);
        return dst;
    }
}
'@
[void][Win32]::SetProcessDPIAware()   # coordonnees en vrais pixels, meme avec la mise a l'echelle Windows

# Toutes les zones ci-dessus sont ecrites pour un ecran 1920x1080 ; sur un autre ecran 16:9 on les multiplie par ce facteur.
# On peut le forcer avec "facteur" dans config.json (0 = automatique).
$script:facteurEcran = 1.0
try {
    $fAuto = [double][System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width / 1920.0
    if ($fAuto -gt 0.3 -and $fAuto -lt 6) { $script:facteurEcran = $fAuto }
} catch { }
if ($cfg.facteur -and [double]$cfg.facteur -gt 0) { $script:facteurEcran = [double]$cfg.facteur }
function Pt($v) { return [int][Math]::Round([double]$v * $script:facteurEcran) }

Write-Host 'Etape 1/4 : outils Windows charges'
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrResult, Windows.Foundation, ContentType = WindowsRuntime]

$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]

function Await($op, [Type]$type) {
    $task = $asTask.MakeGenericMethod($type).Invoke($null, @($op))
    $null = $task.Wait(-1)
    $task.Result
}

# langue de l'interface (fr / en) : reglage du suivi (suivi_reglages.json), sinon langue de Windows
$langue = ''
try {
    $fReg = Join-Path $dossier 'suivi_reglages.json'
    if (Test-Path $fReg) { $rg = Get-Content $fReg -Raw | ConvertFrom-Json; if ($rg.langue) { $langue = [string]$rg.langue } }
} catch { }
if ($langue -ne 'fr' -and $langue -ne 'en') {
    $langue = 'en'
    if ([System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'fr') { $langue = 'fr' }
}
if ($langue -eq 'en') {
    $AFF = @{ bronze = 'bronze'; argent = 'silver'; or = 'gold'; diamant = 'diamond' }
    $AFFC = @('BRONZE', 'SILVER', 'GOLD', 'DIA.')
    $TXT = @{ titre = 'POTENTIAL'; impossible = ' IMPOSSIBLE'; garanti = ' guaranteed'; minimum = ' minimum'; tout = 'anything is possible'; dec = '.' }
} else {
    $AFF = @{ bronze = 'bronze'; argent = 'argent'; or = 'or'; diamant = 'diamant' }
    $AFFC = @('BRONZE', 'ARGENT', 'OR', 'DIA.')
    $TXT = @{ titre = 'POTENTIEL'; impossible = ' IMPOSSIBLE'; garanti = ' garanti'; minimum = ' minimum'; tout = 'tout est possible'; dec = ',' }
}

$script:moteur = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if (-not $script:moteur) {
    try {
        $null = [Windows.Globalization.Language, Windows.Globalization, ContentType = WindowsRuntime]
        $script:moteur = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('en-US'))
    } catch { }
}
if (-not $script:moteur) {
    throw "Le lecteur de texte de Windows n'est pas disponible (il faut une langue installee dans Windows)."
}

Write-Host 'Etape 2/4 : lecteur de texte de Windows pret'
# ---------------------------------------------------------------- Capture + OCR
function Capturer($zone, [int]$ech = 3) {
    $w = [int]$zone[2]; $h = [int]$zone[3]
    $src = New-Object System.Drawing.Bitmap (Pt $w), (Pt $h)
    $g = [System.Drawing.Graphics]::FromImage($src)
    $g.CopyFromScreen((Pt $zone[0]), (Pt $zone[1]), 0, 0, $src.Size)
    $g.Dispose()
    $marge = 12
    $dst = New-Object System.Drawing.Bitmap ($w * $ech + 2 * $marge), ($h * $ech + 2 * $marge)
    $g = [System.Drawing.Graphics]::FromImage($dst)
    $g.Clear($src.GetPixel(0, 0))
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.DrawImage($src, $marge, $marge, $w * $ech, $h * $ech)
    $g.Dispose(); $src.Dispose()
    $dst
}

function Inverser([System.Drawing.Bitmap]$bmp) {
    $cm = New-Object System.Drawing.Imaging.ColorMatrix
    $cm.Matrix00 = -1; $cm.Matrix11 = -1; $cm.Matrix22 = -1
    $cm.Matrix40 = 1; $cm.Matrix41 = 1; $cm.Matrix42 = 1
    $ia = New-Object System.Drawing.Imaging.ImageAttributes
    $ia.SetColorMatrix($cm)
    $out = New-Object System.Drawing.Bitmap $bmp.Width, $bmp.Height
    $g = [System.Drawing.Graphics]::FromImage($out)
    $rect = New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height
    $g.DrawImage($bmp, $rect, 0, 0, $bmp.Width, $bmp.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
    $g.Dispose()
    $out
}

function Lire-Texte([System.Drawing.Bitmap]$bmp) {
    $ms = New-Object System.IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $ms.Position = 0
    $ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($ms)
    $dec = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($ras)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $sb = Await ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $res = Await ($script:moteur.RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult])
    $ras.Dispose(); $ms.Dispose()
    $res.Text
}

# Lit une zone en plusieurs essais : texte blanc isole, image brute, autres echelles (la zone du score en essaie davantage).
# $accepte recoit le texte lu et renvoie $null si ce n'est pas bon : on passe alors a l'essai suivant.
function Lire-Zone($zone, [scriptblock]$accepte, [bool]$consensus = $false) {
    # essais : (mode, echelle[, seuil]) ; mode 0 = texte blanc isole, 1 = image brute
    $essais = @(@(0, [int]$cfg.echelle), @(1, [int]$cfg.echelle), @(0, 3))
    $estScore = (($zone -join ',') -eq ($cfg.zone_score -join ','))
    if ($estScore) {
        $essais += @(, @(1, 3)); $essais += @(, @(1, 2)); $essais += @(, @(0, 2))
        # variantes en plus pour departager un chiffre ambigu (7 lu 1, 5 lu 6...)
        $essais += @(, @(0, 5)); $essais += @(, @(1, 5)); $essais += @(, @(0, 4, 135)); $essais += @(, @(0, 4, 190)); $essais += @(, @(0, 6))
    }
    # consensus : une lecture n'est retenue que si trois essais differents donnent la meme valeur ; sinon la plus frequente
    # (evite qu'un chiffre mal lu, comme 73 lu 13 ou 57 lu 51, soit accepte sur un ou deux essais)
    $votes = @{}; $lectures = @{}; $premier = $null
    foreach ($e in $essais) {
        $img = Capturer $zone $e[1]
        try {
            if ($e[0] -eq 1) {
                $texte = Lire-Texte $img
            } else {
                $seuil = [int]$cfg.seuil_blanc
                if ($e.Count -ge 3) { $seuil = [int]$e[2] }
                $bin = [ImageTools]::TexteClair($img, $seuil)
                try { $texte = Lire-Texte $bin } finally { $bin.Dispose() }
            }
        } finally { $img.Dispose() }
        $r = & $accepte $texte
        if ($null -eq $r) { continue }
        if (-not $consensus -or $r -is [string]) { return $r }
        $cle = [string]$r[0] + '|' + [string]$r[1]
        if ($votes.ContainsKey($cle)) { $votes[$cle] = $votes[$cle] + 1 } else { $votes[$cle] = 1; $lectures[$cle] = $r }
        if ($votes[$cle] -ge 3) { return $r }
        if ($null -eq $premier) { $premier = $r }
    }
    if ($votes.Count -gt 0) {
        $meilleure = $null; $nb = 0
        foreach ($k in $votes.Keys) { if ($votes[$k] -gt $nb) { $nb = $votes[$k]; $meilleure = $k } }
        # une seule lecture isolee contre d'autres divergentes : on garde la premiere obtenue
        if ($nb -ge 2) { return $lectures[$meilleure] }
    }
    return $premier
}

# Score affiche par un seul chiffre (ex. oies : "3" a cote de la coupe) : l'OCR ne lit pas un chiffre isole.
# On colle la capture deux fois cote a cote : "3 3" est lu normalement. Renvoie le nombre, ou $null.
function Lire-Chiffre-Seul($zone) {
    foreach ($copies in @(2, 3)) {
    foreach ($e in @(@(0, [int]$cfg.echelle), @(1, [int]$cfg.echelle), @(0, 3), @(1, 3), @(0, 4), @(0, 2))) {
        $img = Capturer $zone $e[1]
        try {
            if ($e[0] -eq 0) { $src = [ImageTools]::TexteClair($img, [int]$cfg.seuil_blanc) } else { $src = $img }
            try {
                $marge = [int]($src.Height / 2)
                $dbl = New-Object System.Drawing.Bitmap ($copies * $src.Width + ($copies - 1) * $marge), $src.Height
                try {
                    $gd = [System.Drawing.Graphics]::FromImage($dbl)
                    try {
                        $gd.Clear([System.Drawing.Color]::White)
                        for ($c = 0; $c -lt $copies; $c++) {
                            $gd.DrawImage($src, ($c * ($src.Width + $marge)), 0, $src.Width, $src.Height)
                        }
                    } finally { $gd.Dispose() }
                    $texte = Lire-Texte $dbl
                } finally { $dbl.Dispose() }
            } finally { if ($e[0] -eq 0) { $src.Dispose() } }
        } finally { $img.Dispose() }
        # confusions frequentes de l'OCR sur un chiffre isole
        $texte = [regex]::Replace([string]$texte, '[Ss$]', '5')
        $texte = [regex]::Replace($texte, '[Oo]', '0')
        $texte = [regex]::Replace($texte, '[Bb]', '8')
        $texte = [regex]::Replace($texte, '[Il|]', '1')
        $nb = [regex]::Matches($texte, '\d+(?:[.,]\d+)?')
        if ($nb.Count -ge 2 -and $nb[0].Value -eq $nb[1].Value) {
            return [double]::Parse(($nb[0].Value -replace ',', '.'), $cultureInv)
        }
        # "55" lu d'un bloc : le meme chiffre repete
        $chiffres = ([regex]::Matches($texte, '\d') | ForEach-Object { $_.Value }) -join ''
        if ($chiffres.Length -ge 2 -and ($chiffres.ToCharArray() | Select-Object -Unique).Count -eq 1) {
            return [double]::Parse($chiffres.Substring(0, 1), $cultureInv)
        }
    }
    }
    return $null
}

# Chiffre seul (ex. "6") lu DANS sa ligne : on capture aussi la distance a gauche ("160 - 240m 6") ; l'OCR lit bien une ligne
# complete alors qu'il ignore un chiffre isole. Le chiffre est ce qui suit le "m". Deux lectures identiques sont exigees.
function Lire-Chiffre-Ligne($zone) {
    $dec = 110
    $large = @(([int]$zone[0] - $dec), [int]$zone[1], ([int]$zone[2] + $dec), [int]$zone[3])
    $votes = @{}
    $trace = ''
    # essais : (mode, echelle) ; mode 2 = distance et score rapproches (l'OCR ignore un chiffre isole loin du reste du texte)
    foreach ($e in @(@(2, 3), @(2, 4), @(2, 2), @(0, 4), @(1, 4), @(0, 3))) {
        $img = Capturer $large $e[1]
        try {
            $texte = ''
            if ($e[0] -eq 1) { $texte = Lire-Texte $img }
            else {
                $bin = [ImageTools]::TexteClair($img, [int]$cfg.seuil_blanc)
                try {
                    if ($e[0] -eq 0) { $texte = Lire-Texte $bin }
                    else {
                        $comp = Rapprocher-Score $bin $e[1]
                        if ($comp -and $script:nLogComp -lt 3) {
                            $script:nLogComp = $script:nLogComp + 1
                            try { $dbgc = Join-Path $dossier 'debug'; New-Item -ItemType Directory -Force -Path $dbgc | Out-Null; $comp.Save((Join-Path $dbgc ('comp_' + $script:nLogComp + '.png'))) } catch { }
                        }
                        if ($comp) { try { $texte = Lire-Texte $comp } finally { $comp.Dispose() } }
                    }
                } finally { $bin.Dispose() }
            }
        } finally { $img.Dispose() }
        $trace += ('[' + $e[0] + '/' + $e[1] + ':' + ([string]$texte) + ']')
        # apres le "m" de la distance : un chiffre seul ("6") ou une petite plage ("6 - 7")
        if ($e[0] -eq 2) {
            # image recollee : le "m" est souvent mal lu, on se fie a la forme du score (chiffre seul ou plage)
            if ($script:ratioScore -lt 1.05) { $m = [regex]::Match([string]$texte, '(?<![0-9])([0-9SsOoIl|]{1,2})\s*$') }
            else { $m = [regex]::Match([string]$texte, '([0-9SsOoIl|]{1,2})\s*\S{0,2}\s*([0-9SsOoIl|]{1,2})\s*$') }
        }
        else {
            $m = [regex]::Match([string]$texte, '[mM]\s*([0-9SsOoIl|]{1,2})(?:\s*[-\u2013\u2014.\u00B7~]\s*([0-9SsOoIl|]{1,2}))?\s*$')
            if (-not $m.Success -and $script:ratioScore -lt 1.05) { $m = [regex]::Match([string]$texte, '^\s*([0-9]{1,2})\s*$') }
        }
        if (-not $m.Success) { continue }
        $c1 = $m.Groups[1].Value; $c2 = $m.Groups[2].Value
        foreach ($k in 1, 2) {
            if ($k -eq 1) { $c = $c1 } else { $c = $c2 }
            if ($c) {
                $c = [regex]::Replace($c, '[Ss]', '5'); $c = [regex]::Replace($c, '[Oo]', '0'); $c = [regex]::Replace($c, '[Il|]', '1')
                if ($k -eq 1) { $c1 = $c } else { $c2 = $c }
            }
        }
        if ($c1 -notmatch '^\d{1,2}$') { continue }
        if ($c2 -and $c2 -notmatch '^\d{1,2}$') { continue }
        if (-not $c2) { $c2 = $c1 }
        $cle = $c1 + '|' + $c2
        if ($votes.ContainsKey($cle)) { return @([double]::Parse($c1, $cultureInv), [double]::Parse($c2, $cultureInv)) }
        $votes[$cle] = 1
    }
    # une seule lecture ce coup-ci : on l'accepte si le coup precedent (moins de 3 s) avait lu la meme chose
    if ($votes.Count -eq 1) {
        $cle1 = @($votes.Keys)[0]
        if ($script:vLigne -and $script:vLigne.cle -eq $cle1 -and ((Get-Date) - $script:vLigne.t).TotalSeconds -lt 3) {
            $script:vLigne = $null
            $parts = $cle1.Split('|')
            return @([double]::Parse($parts[0], $cultureInv), [double]::Parse($parts[1], $cultureInv))
        }
        $script:vLigne = @{ cle = $cle1; t = (Get-Date) }
    }
    # echec : on garde la trace de ce que l'OCR a renvoye (80 echecs au maximum par lancement)
    if ($script:nLogLigne -lt 80) {
        $script:nLogLigne = $script:nLogLigne + 1
        try { Add-Content -Path (Join-Path $dossier 'ocr_ligne_log.txt') -Value ((Get-Date -Format 'HH:mm:ss') + ' ratio=' + $script:ratioScore + ' ' + $trace) -Encoding ASCII } catch { }
    }
    return $null
}

# Image "distance + score" : on coupe la ligne a son plus grand vide (entre "m" et le score) et on recolle les deux
# morceaux presque cote a cote, pour que l'OCR lise une vraie ligne de texte. $bin = texte noir sur blanc.
function Rapprocher-Score([System.Drawing.Bitmap]$bin, [int]$ech) {
    $w = $bin.Width; $h = $bin.Height
    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $data = $bin.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $octets = New-Object 'byte[]' ($data.Stride * $h)
        [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $octets, 0, $octets.Length)
        $stride = $data.Stride
    } finally { $bin.UnlockBits($data) }
    $col = New-Object 'bool[]' $w
    $miny = $h; $maxy = -1
    for ($y = 0; $y -lt $h; $y++) {
        $ligne = $y * $stride
        for ($x = 0; $x -lt $w; $x++) {
            if ($octets[$ligne + 4 * $x] -lt 128) {
                $col[$x] = $true
                if ($y -lt $miny) { $miny = $y }
                if ($y -gt $maxy) { $maxy = $y }
            }
        }
    }
    if ($maxy -lt 0) { return $null }
    $prem = -1; $gapMax = 0; $gapDeb = -1; $gapFin = -1; $dernierInk = -1
    for ($x = 0; $x -lt $w; $x++) {
        if (-not $col[$x]) { continue }
        if ($prem -lt 0) { $prem = $x }
        if ($dernierInk -ge 0 -and ($x - $dernierInk - 1) -gt $gapMax) { $gapMax = $x - $dernierInk - 1; $gapDeb = $dernierInk; $gapFin = $x }
        $dernierInk = $x
    }
    if ($gapMax -lt (20 * $ech)) { return $null }
    $hh = $maxy - $miny + 1
    $lw = $gapDeb - $prem + 1; $rw = $dernierInk - $gapFin + 1
    $script:ratioScore = $rw / [double]$hh
    $esp = 5 * $ech; $pad = 12
    $canvas = New-Object System.Drawing.Bitmap ($lw + $esp + $rw + 2 * $pad), ($hh + 2 * $pad)
    $gd = [System.Drawing.Graphics]::FromImage($canvas)
    try {
        $gd.Clear([System.Drawing.Color]::White)
        $gd.DrawImage($bin, (New-Object System.Drawing.Rectangle $pad, $pad, $lw, $hh), (New-Object System.Drawing.Rectangle $prem, $miny, $lw, $hh), [System.Drawing.GraphicsUnit]::Pixel)
        $gd.DrawImage($bin, (New-Object System.Drawing.Rectangle ($pad + $lw + $esp), $pad, $rw, $hh), (New-Object System.Drawing.Rectangle $gapFin, $miny, $rw, $hh), [System.Drawing.GraphicsUnit]::Pixel)
    } finally { $gd.Dispose() }
    return $canvas
}

# Chiffre seul (ex. "6" a cote de la coupe) : l'OCR ne le lit pas, mais il lit tres bien le format "6 - 6" des plages.
# On decoupe le chiffre, puis on fabrique l'image "chiffre - chiffre" et on la fait lire. Renvoie le nombre, ou $null.
function Lire-Chiffre-Tiret($zone) {
    foreach ($ech in @([int]$cfg.echelle, 3, 4)) {
        $img = Capturer $zone $ech
        try {
            $bin = [ImageTools]::TexteClair($img, [int]$cfg.seuil_blanc)
            try {
                $rect = New-Object System.Drawing.Rectangle 0, 0, $bin.Width, $bin.Height
                $data = $bin.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
                try {
                    $octets = New-Object 'byte[]' ($data.Stride * $bin.Height)
                    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $octets, 0, $octets.Length)
                    $stride = $data.Stride
                } finally { $bin.UnlockBits($data) }
                $minx = $bin.Width; $maxx = -1; $miny = $bin.Height; $maxy = -1
                for ($y = 0; $y -lt $bin.Height; $y++) {
                    $ligne = $y * $stride
                    for ($x = 0; $x -lt $bin.Width; $x++) {
                        if ($octets[$ligne + 4 * $x] -lt 128) {
                            if ($x -lt $minx) { $minx = $x }
                            if ($x -gt $maxx) { $maxx = $x }
                            if ($y -lt $miny) { $miny = $y }
                            if ($y -gt $maxy) { $maxy = $y }
                        }
                    }
                }
                if ($maxx -lt 0) { continue }
                $gw = $maxx - $minx + 1; $gh = $maxy - $miny + 1
                if ($gh -lt 8 -or $gw -gt (2 * $gh)) { continue }
                $pad = [int]$gh; $gap = [int]($gh / 2); $dw = [int]($gh * 0.6); $dh = [Math]::Max(2, [int]($gh / 9))
                $larg = 2 * $pad + 2 * $gw + 2 * $gap + $dw
                $canvas = New-Object System.Drawing.Bitmap $larg, ($gh + 2 * $pad)
                try {
                    $gd = [System.Drawing.Graphics]::FromImage($canvas)
                    try {
                        $gd.Clear([System.Drawing.Color]::White)
                        $srcR = New-Object System.Drawing.Rectangle $minx, $miny, $gw, $gh
                        $d1 = New-Object System.Drawing.Rectangle $pad, $pad, $gw, $gh
                        $d2 = New-Object System.Drawing.Rectangle ($pad + $gw + 2 * $gap + $dw), $pad, $gw, $gh
                        $gd.DrawImage($bin, $d1, $srcR, [System.Drawing.GraphicsUnit]::Pixel)
                        $gd.DrawImage($bin, $d2, $srcR, [System.Drawing.GraphicsUnit]::Pixel)
                        $gd.FillRectangle([System.Drawing.Brushes]::Black, ($pad + $gw + $gap), ($pad + [int](($gh - $dh) / 2)), $dw, $dh)
                    } finally { $gd.Dispose() }
                    $texte = Lire-Texte $canvas
                } finally { $canvas.Dispose() }
            } finally { $bin.Dispose() }
        } finally { $img.Dispose() }
        $texte = [regex]::Replace([string]$texte, '[Ss$]', '5')
        $texte = [regex]::Replace($texte, '[Oo]', '0')
        $texte = [regex]::Replace($texte, '[Bb]', '8')
        $texte = [regex]::Replace($texte, '[Il|]', '1')
        $nb = [regex]::Matches($texte, '\d+')
        if ($nb.Count -ge 2 -and $nb[0].Value -eq $nb[1].Value) {
            return [double]::Parse($nb[0].Value, $cultureInv)
        }
    }
    return $null
}

# Vrai s'il y a du texte clair dans la zone du score (un "0" seul n'est souvent pas lu par l'OCR).
function Encre-Presente($zone) {
    $img = Capturer $zone ([int]$cfg.echelle)
    try {
        $bin = [ImageTools]::TexteClair($img, [int]$cfg.seuil_blanc)
        try {
            $rect = New-Object System.Drawing.Rectangle 0, 0, $bin.Width, $bin.Height
            $data = $bin.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            try {
                $octets = New-Object 'byte[]' ($data.Stride * $bin.Height)
                [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $octets, 0, $octets.Length)
            } finally { $bin.UnlockBits($data) }
            return ([Array]::IndexOf($octets, [byte]0) -ge 0)
        } finally { $bin.Dispose() }
    } finally { $img.Dispose() }
}

# ---------------------------------------------------------------- Especes et calcul
function Normaliser([string]$s) {
    $d = $s.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $d.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne 'NonSpacingMark') { [void]$sb.Append($c) }
    }
    ($sb.ToString().ToLower() -replace '[^a-z ]', '' -replace '\s+', ' ').Trim()
}

$especes = @{}
$json = Get-Content (Join-Path $dossier 'especes.json') -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($p in $json.PSObject.Properties) {
    if ($p.Name.StartsWith('_')) { continue }
    # le nom est normalise (minuscules, sans accents ni apostrophes) : on peut l'ecrire comme dans le jeu
    $especes[(Normaliser $p.Name)] = @{
        argent  = [double]$p.Value.argent
        or      = [double]$p.Value.or
        diamant = [double]$p.Value.diamant
    }
}

# noms anglais (especes_en.json) : ils pointent vers la meme entree que le nom francais
$alias = @{}
$fichierEn = Join-Path $dossier 'especes_en.json'
if (Test-Path $fichierEn) {
    try {
        $jsonEn = Get-Content $fichierEn -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $jsonEn.PSObject.Properties) {
            if ($p.Name.StartsWith('_')) { continue }
            $cibleEn = Normaliser ([string]$p.Value)
            if ($especes.ContainsKey($cibleEn)) { $alias[(Normaliser $p.Name)] = $cibleEn }
        }
    } catch { Write-Host ('especes_en.json illisible : ' + $_) }
}
Write-Host ('Etape 3/4 : {0} especes chargees (+ {1} noms anglais)' -f $especes.Count, $alias.Count)

# Especes qui ont un Great One (great_one.json) : un petit logo s'affiche pour elles
$grandsUns = @{}
$fichierGO = Join-Path $dossier 'great_one.json'
if (Test-Path $fichierGO) {
    try {
        $jsonGO = Get-Content $fichierGO -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($nomGO in $jsonGO.especes) {
            $cleGO = Normaliser ([string]$nomGO)
            $grandsUns[$cleGO] = $true
            if (-not $especes.ContainsKey($cleGO)) { Write-Host ("great_one.json : espece absente de especes.json : " + $nomGO) }
        }
    } catch { Write-Host ('great_one.json illisible : ' + $_) }
}
Write-Host ('{0} especes avec un Great One' -f $grandsUns.Count)
# logo personnalise : si un fichier great_one.png est present a cote du script, il remplace l'etoile
# logo integre au script (PNG blanc 64x64 encode en texte) : aucun fichier a copier
$logoBase64 = 'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAP9UlEQVR42u1aeYxd1Xk/59373mxvPGBMDFExIdCCoJCqLKFEDaFkUUgaFsuQFioUKjVJi9KkpBBCw4S2UVGA0KQESlNALUpihqZLSKhCDUPALUtNMMhQNMQe48x4lvfmLueeffv6B+e4l6exPcbGhGY+yXrjd887y7f8vt/3nYvQsizLsizLsizLsrwZAgANAEh+UQ+f9igC/yJZvYEQQkqpk621l9WeJf/fD7/rgNba33fOTQIAKKW+VhTFoW9VJeClWH1sbCyJVgeABwEAnHPAOdcAANbaF4QQ54TxOHrJHubEbwll1TcJAJ9yzhUQRCklvPfgvQdjDBhjnNb6qn0JiTcdOwBgcG8WAoBjAeBfAAC89wAAoLXeQCl9lzHmo9baxwAAOOcmeMYjSqlfXQwg499VVb3NGHPum6KE6J7OuRustZcvYul6rP8eAExHqzvnuLX2qvp84+PjqTHmGwAAUsqooFIIcUV9TH3tmZmZdyilgHN+yUHHjmCVPufc0wBwbM3idasfBgB3xFgPn/+jtT69ng3qG2eMrXXObXXOAaXUB0Wsn5+fPzIeMq6DEEKU0o3Oudksy0YOWiqtHfDTzrkfLUZoAOAc59yL0eWdc2CM+Wov0kdrhkOlCCFUFMVpWuttQghHCLEAAMaYCcbY+bX5+xBCaG5u7hMAAEKIvzgoXhDRWQhxDAB0rLVXhu9b4bMfAK6vx7pzblII8f66AuNGpZRfkFJeFYkRACSjo6ON8fHx/qqqvumcA0KIl1KCMQaUUrfPzs6ujsrbvn37kZTSSmtdFUXxzqVkjwMV+/8c0Lwvup3W+gwAeCakNAif93POj6odENdACxtjtkgpn0cI4Z5naNOmTYOEkLMZY89praGqKhe84WVjzIfjngghtwEAlGW5vr7HN+zwWuvTnHPaOfcPccPW2quttTJa3Vo7r7X+1G5SYRLi/QxrrRNCGKXUr/WGRBw/MTHRxxj7mDEmY4w5zjl474ExdjNCCHU6nfONMSCltFVVnYMQQpFzHFDaGkHGOTcecvjFAICNMR8M6O2Cy48rpU4KVmwCQBMAkvHx8TS4fx8AYKXUjTEzcM6vBgA8MTHRF0MkeEwrYkNVVeuklIQQYoui0OF3Z23evHmoLMsdAACU0g2LYEvjdcd7r9WMMR8NyDxPCDk8fPeN6PZKqZuj9uvFzmJijHnBew9aa+Ccb1rKXmZmZk5ijHWtteCcM5TSWxBCqCzLrwCAV0o5zvm6fQFEvCfrK6U+19fX9xBC6AWEUOqcezRJkjONMfe2Wq3LAWCFtXYHQuhnUsrPDQ8PbwibbWCMnTHmHGvtiQBAkiRpIIRwo9Gg1tr39Pf3f9Za64UQqL+/v+G9/1KSJE+naboaIeSdc9h7P2itbSul7j7kkENKjDHMzs6e0m63bx0aGvotxti2oaGhEzudzhntdvvHGGNsrX1RSnnmqlWreFmWI0mSnNdut9djjO0+pzqt9ZXW2pcCobkkUFZnjPntwOsvllL+V57nx9StHt2OUvp52I1Ya721FgghoJTy9WeRNwAAVFV1UwiN17hzURTXcs495/y9IURepJR65xxUVXUpQghxzu8hhHxyn1NkdLnp6elBrXWltb7eWrshxPq2TqczHDZx3NTU1FGLuXycY25u7j1CiCdDzDohhJFSOmstWGtBCAHGGC+ldIwxSym1Ibc/2e12z9wNLsW5zyqK4liMMaqq6obwO88Y26CUulRK+ex+o76U8q6weR3A768XQfbGnuYYGxsbYIx9WSlFQkrzUkqQUgKlFBhjUFWVj2guhPjze+65p39Plutdc2Zm5gzGmMuyzBdFYYP3fPV1E6RoUULI2jCZDhT1vEh5AQCPjo7urWxNMH4Vanbu3Hm61rpjjPHGGM8Yg7IsoSxLzzn3xpid8/Pzv4kQQhjjvW48egMA4HXr1iVVVT2htYY8zx1jjBRFceySuUE95dXdeMuWLW0p5X9ba2P+/aN91WpU2OTkZL/WegcAAGPMMcZsWZY2z3MnhICqqnYENrlPvD6OFUI8qpQCYwwwxu5b7PD1WmIp6S8NYHJVBCet9cN15rZUUAUAzDn/eDi8jlVfyN+QZZkKjO6Kem2w1FCdnp4+QQjB8zz3WmsvpfzIUpomu6wuhPgAAByHMYaa1vyr3oj/TUrJtdbIe3+mlPJ4jDHszf3r+8QYQ5qmFyCEXH9/fxNjbBlj11dV9YU0TVW73W5Za12r1boQYwxh7aVIAyGEVqxY8eH+/v4BhBBIKY3Welt9nmj5ycnJfsbYqbs8oaaAc7XW368xsV1WHhsbS6SUzwshInO7pl6j95TDeLEGBgAcorWeD0D6GoTvdDqnCSH+M8ydRZJVd9+9zI+VUv9hrQVKKVRV9cr09PRgz/rRm7/IGLvwNfPXEP8R59xt4btm/PHo6GjDGPNjay1orUFK+fTeYinm7biw1vpa7z1QSr80OjraqoVGGtZICSF/5pwDIcRXeur/PWYZQsgJQghZlqUL2eXZGiPdFQZVVV1WVVU08v/hTPxPVVUne+9BSnlRTQlNAMBSyntDjDrOOZdS/nJ9E1mWjczNzbUBoB0tWFeklPIzkbT0IvzY2NiuTJFl2dmU0uvDmLSW5t62c+fOwwkhh5dleXwgR5FwfREAoCgKGXDqgYBTjViql2X5KwEjzl0UxOMXnPO7nXM5IeTE+nPO+d8FBYjgxrcG7TbD86uNMaWUckoI0XXO/VBKeUI88N44Q9xw73663e4KpdTXhRALjDEihCBVVf3Vjh07BqJ3CiGeMsZAnucqhNHd9QNu3bp1xFo7UVXVo7vdQ/QCzvlRQgirlCqVUrcbY84J5esfBC0ray1IKR/rcdNUa31N7AU458BaO2ut/fTY2Firtyewh9BpRoUZYy4yxrwUqbG1djul9IPRawAAdzqd0znntigKH6vEsiz/OBjlaCnldUKIZ51zUBTFGXs0Qg0LPhtTVKjXNwgh1kspIc9zX5alU0qpuJlNmzY14xwLCwtnCSE2ho34UD88Z4z50J7a3fVY3bp164hz7tagRDDGgNZ6PWPs7bXDR4+9y3sPeZ6bLMuclBIIIQ9SSm+vqiqPyivL8m+jxyypEGKMXaCU2hpcCqy1kOc5lGUZmZa31k5TSt9Vq/1ThBB65ZVXDmWM3QUAQAgBxhg450BK+a0tW7a099RFZoydqbXe4r2HALrzSqlP9HCKRlxHSvlTxpjPssxlWQbdbtdLKUEpFQstoJTevE/kLQ4MrefvBdd3eZ7bQF0haltrPVWW5fG9/b6Iuoyxl4OFZCimniqK4tTeZmin0xk2xtyilOLGGHDOgVLqYSnl8b0dYQBoTExM9HHOf6SUgoWFBZvnOQQFuE6no4UQIISYK4ri4td1d1A7CGaMfVlKueCcgzzPTVEUPijBKqVAKbWNUvrr9TiPHIEQcqIQ4snwWx2sw7TW18UxnPP3GmM2h54fKKWElPL6RTrRODZOhRD/BACwsLBgsiyDhYUF3+12Nec8Wv+Hs7OzJ+/XxUk9VyqlTpFSbo7UNWAB5HnuOOegtZZ5nl/U0xdIQ8y2hBB/KaW0nHPI8zy2tB6QUl4npfSMMeCce631Txhj7+6tT0ZHR3e13pVS3wyH19Hti6KIJO2pnhb6gW2VSymvFUJ0CSEuz3NPCIGiKAylFKSUoizL82r5vxFdN+Ti35BSPgMAkGWZFkKAcw7KsjQBcL8d01uP1XdlD8bYTTXL+4WFBR8ywCzn/I7Yq1hqFbgkLl8UxenGmAuNMecmSfIEQugHaZoiAPDOOUAIpVprr5TqGxgYeEApdQXG2GCMfaPRcAihBADSkZGRJ7Zv3/4hIcTtAwMDzdAbgCRJUs75LWVZ/smaNWtEzCqhlIbYztJaXz04OPj5PM8txjgBAAQAttlseoTQY0qp+5vN5uosy47udru/hBCC/brajlqXUr4PY3xTX1/fqbU7P2StRVpr5JxzgchAmqaNNE1to9G4wzl3T7vd3txTXTqMMRBC1rZarbswxglj7A9Xrlx5b40HmBoBW4MQujRJkvOdc+9WSrnQfkdJkqR9fX0oSRLUarViFkEIoVJK+ZlVq1b9IwA0MMZ+f+72McYYduzYsXLFihWnaa1PGhoaOgVjvMYYc4z3/ojh4eEBAECcc+ScM41GozEyMpIwxnSaphsB4DvGmO+vWLGiU587y7KTEUKNlStXPgcALYyxjncBa9aseX+SJOu01ucPDg4ewjlHUkqNMW61222UpikihKhGo7Gl2Wxuo5T+TGu9o7+/f76vr+/Fdrv93AG/FOmVdevWJRs3bhwmhKyllD5CCJEh30OWZTrLMhPrfsbYnNb637XW9xFCLoix3oMvJwghbhBCvCClBOccLCwsuG63axhjEHiFZIw9VBTFJ7dv337kwbwRxmNjY/GCo4kxRoyx0znnH49jpqenVxVFcSVjbHPccFVV0O12dZ7noJQCrXVE69titVhV1fu11j9gjFWRPHU6HVOWJTjngDHmCSE/ybLsurm5uWPjekKI9xVFsS7M04z3i2/o/WC9D0AI+Xqw7stKqb/RWp8Vx+zcufP0sixvpJS+HG6HozWZlNJKKccjLS3L8u8BALrdrup2uza2taqqmqSUfi1y+GCId3DOR6uqeiYo67434/2ACI4PGWMsISTWDSCl3MQ5/9P43gBCCOV5vraqqvvLspTGGAiM8OFIoSmlz8eXIwghjFL6rwsLC5fU1juUc34553y8qiplrYWiKEAI4Sml396fS9F0fxSBMSYY40RrbbIsQwCQDA0NnTowMHAqpfRGIcTj3vvvDg4OrscYf29ubu44a+1F/f39v+uc6wa6DN775zjnVGv9La3146tXr/4pAGDG2McA4HeqqvrIwMDAsDEGSSkRY8wghKDZbLYAYGXU00F/RYZS+p1wE6OrqnJVVTlCiC6Kgud5brTWEFrp81LK75ZleRhCCD344IN9sShajJNwzi8TQkxEIAw8X2ZZJvM8N3me+zzPtVJqt93fA/aK255kZmbmpDRND0+SxIa5cJIkyjknMcaEUmrcq/WoOOKIIw4bGBjYukTidWiz2RyYmprCw8PD6eDgYAoAI/jVRkHive8LjdYUACZXrlz5SkzXB1UBe/GSY6y1R6dpqo0xsXH5dqXUllWrVr1YJyhx84SQs1ut1irvfRchZNI0je8kVAc0rx8oCQXKov+klI/WLzk556Ysy/Wzs7Pv3F3nOMuy8ymlT8WuUriIgaIoyqmpqaNqtUV9Lfzz9FIkRgihO++8s8kYe8laC1VVPT4/P3/d5OTkCUv1yqmpqbO63e6NRVE8H+4NIeb/NzzHH6AXqXBRFB/I83xtPcz2ZrHew23atKmZ5/mFc3Nz19SqxLfeW+WBPTb2sQ+Rorey1BqXeD+9KXnLK2NZlmVZlmVZluXnU/4X5nR4Vf0YQXYAAAAASUVORK5CYII='
$logoGO = $null
$fichierLogo = Join-Path $dossier 'great_one.png'
if (Test-Path $fichierLogo) {
    try { $logoGO = [System.Drawing.Image]::FromFile($fichierLogo); Write-Host 'Logo Great One : great_one.png' }
    catch { Write-Host ('great_one.png illisible : ' + $_) }
}
if (-not $logoGO) {
    try {
        $octetsLogo = [Convert]::FromBase64String($logoBase64)
        $script:fluxLogo = New-Object System.IO.MemoryStream (,$octetsLogo)
        $logoGO = [System.Drawing.Image]::FromStream($script:fluxLogo)
        Write-Host 'Logo Great One : integre au script'
    } catch { Write-Host ('Logo integre illisible : ' + $_) }
}

function Trouver-Espece([string]$texte) {
    $n = Normaliser $texte
    if ($n.Length -lt 3) { return $null }
    if ($especes.ContainsKey($n)) { return $n }
    if ($alias.ContainsKey($n)) { return $alias[$n] }
    $meilleur = $null; $dmin = 99
    foreach ($nom in (@($especes.Keys) + @($alias.Keys))) {
        if ([Math]::Abs($nom.Length - $n.Length) -gt 4) { continue }
        $dist = [Win32]::Dist($n, $nom)
        if ($dist -lt $dmin) { $dmin = $dist; $meilleur = $nom }
    }
    if ($meilleur -and $dmin -le [Math]::Max(1, [Math]::Floor($meilleur.Length * 0.25))) {
        if ($alias.ContainsKey($meilleur)) { return $alias[$meilleur] }
        return $meilleur
    }
    # texte lu mais inconnu : on le garde pour le signaler dans la console
    if ($n.Length -ge 4 -and $n.Length -gt $script:inconnu.Length) { $script:inconnu = $n }
    return $null
}

$cultureInv = [System.Globalization.CultureInfo]::InvariantCulture
function Trouver-Score([string]$texte) {
    $m = [regex]::Match($texte, '(\d+(?:[.,]\d+)?)\D{1,4}(\d+(?:[.,]\d+)?)')
    if (-not $m.Success) { return $null }
    $bas = [double]::Parse(($m.Groups[1].Value -replace ',', '.'), $cultureInv)
    $haut = [double]::Parse(($m.Groups[2].Value -replace ',', '.'), $cultureInv)
    return @($bas, $haut)
}

$RANGS = @('bronze', 'argent', 'or', 'diamant')

function Probas($bas, $haut, $s) {
    if ($haut -lt $bas) { $t = $bas; $bas = $haut; $haut = $t }
    $b = @(-1e9, $s['argent'], $s['or'], $s['diamant'], 1e9)
    $r = [ordered]@{}
    for ($i = 0; $i -lt 4; $i++) {
        $a = $b[$i]; $bb = $b[$i + 1]
        if ($haut -eq $bas) {
            $p = if ($a -le $bas -and $bas -lt $bb) { 1.0 } else { 0.0 }
        } else {
            $p = [Math]::Max(0.0, [Math]::Min($haut, $bb) - [Math]::Max($bas, $a)) / ($haut - $bas)
        }
        $r[$RANGS[$i]] = $p
    }
    $r
}

function Message-Rang($probs) {
    $possibles = @($RANGS | Where-Object { $probs[$_] -gt 0 })
    if ($possibles.Count -eq 0) { return '?' }
    $pire = $possibles[0]; $meilleur = $possibles[-1]
    $parties = @()
    if ($meilleur -ne 'diamant') { $parties += ($AFF[$RANGS[[array]::IndexOf($RANGS, $meilleur) + 1]].ToUpper() + $TXT.impossible) }
    if ($possibles.Count -eq 1) { $parties += ($AFF[$pire] + $TXT.garanti) }
    elseif ($pire -ne 'bronze') { $parties += ($AFF[$pire] + $TXT.minimum) }
    if ($parties.Count -eq 0) { return $TXT.tout }
    $parties -join ' | '
}

# ---------------------------------------------------------------- Mode calibrage
if ($Calibrer) {
    Write-Host 'CALIBRAGE : tu as 15 secondes. Retourne dans le jeu (Alt+Tab),'
    Write-Host 'mets les jumelles sur un animal pour que sa fiche soit bien visible, et ne bouge plus.'
    for ($k = 15; $k -ge 1; $k--) { Write-Host -NoNewline "$k "; Start-Sleep -Seconds 1 }
    Write-Host ''
    Write-Host 'Capture en cours...'
    $dbg = Join-Path $dossier 'debug'
    New-Item -ItemType Directory -Force -Path $dbg | Out-Null
    $ecran = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $img = New-Object System.Drawing.Bitmap $ecran.Width, $ecran.Height
    $g = [System.Drawing.Graphics]::FromImage($img)
    $g.CopyFromScreen($ecran.Location, [System.Drawing.Point]::Empty, $ecran.Size)
    $stylo = New-Object System.Drawing.Pen ([System.Drawing.Color]::Red), 2
    foreach ($z in 'zone_nom', 'zone_score') {
        $v = $cfg[$z]
        $g.DrawRectangle($stylo, [int]$v[0], [int]$v[1], [int]$v[2], [int]$v[3])
        $c = Capturer $v
        $c.Save((Join-Path $dbg "$z.png"))
        $c.Dispose()
        foreach ($e2 in 2, 3, 4) {
            $c2 = Capturer $v $e2
            $i2 = Inverser $c2
            $b2 = [ImageTools]::TexteClair($c2, [int]$cfg.seuil_blanc)
            if ($e2 -eq 4) { $b2.Save((Join-Path $dbg ($z + '_blanc.png'))) }
            Write-Host ("{0} echelle {1} : blanc='{2}' | normal='{3}' | inverse='{4}'" -f $z, $e2, (Lire-Texte $b2), (Lire-Texte $c2), (Lire-Texte $i2))
            $c2.Dispose(); $i2.Dispose(); $b2.Dispose()
        }
    }
    $g.Dispose()
    $img.Save((Join-Path $dbg 'ecran.png'))
    Write-Host ''
    Write-Host ('Ecran : {0}x{1}' -f $ecran.Width, $ecran.Height)
    Write-Host ('Espece reconnue : ' + (Lire-Zone $cfg.zone_nom { param($t) Trouver-Espece $t }))
    $sc = Lire-Zone $cfg.zone_score { param($t) Trouver-Score $t }
    if ($sc) { Write-Host ('Score reconnu : {0} - {1}' -f $sc[0], $sc[1]) } else { Write-Host 'Score reconnu : rien' }
    Write-Host "Images enregistrees dans : $dbg"
    return
}

# ---------------------------------------------------------------- Fenetre overlay
$LARGEUR = 352; $HAUTEUR = 90
$LW = Pt $LARGEUR; $LH = Pt $HAUTEUR   # taille reelle de la fenetre (dessin en 352x90, agrandi si besoin)
$POSX = Pt $cfg.overlay_pos[0]; $POSY = Pt $cfg.overlay_pos[1]
$script:etat = $null
$script:visible = $false
$script:dernier = ''
$script:dernierInconnu = ''
$script:inconnu = ''
$script:candidat = ''
$script:nCandidat = 0
$script:echecs = 0
$script:dernierKO = ''
$script:nomCourant = ''
$script:douteux = ''

function Couleur([string]$hex) { [System.Drawing.ColorTranslator]::FromHtml($hex) }
# couleurs relevees sur la barre de potentiel du jeu
$couleurs = @{ bronze = '#c97a33'; argent = '#d0d0d0'; or = '#ffc42e'; diamant = '#8fe3fd' }

# Police : la plus proche de celle du jeu parmi celles installees dans Windows
# (condensee, comme le texte des fiches). On peut forcer une police avec "police" dans config.json.
$nomPolice = 'Arial'
$installees = (New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }
foreach ($cand in @('Bahnschrift SemiBold Condensed', 'Bahnschrift Condensed', 'Arial Narrow')) {
    if ($installees -contains $cand) { $nomPolice = $cand; break }
}
if ($cfg.police) { $nomPolice = [string]$cfg.police }
Write-Host ('Police utilisee : ' + $nomPolice)

function Nouvelle-Police([single]$taille, [bool]$gras) {
    $style = if ($gras) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    try { return New-Object System.Drawing.Font($nomPolice, $taille, $style, [System.Drawing.GraphicsUnit]::Pixel) }
    catch { return New-Object System.Drawing.Font($nomPolice, $taille, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel) }
}

function Dessiner-LogoGO($g, [single]$cx, [single]$cy, [single]$rayon) {
    if ($logoGO) {
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($logoGO, [single]($cx - $rayon), [single]($cy - $rayon), [single]($rayon * 2), [single]($rayon * 2))
        return
    }
    $fond = New-Object System.Drawing.SolidBrush (Couleur '#141414')
    $dore = New-Object System.Drawing.SolidBrush (Couleur '#ffc42e')
    $g.FillEllipse($fond, [single]($cx - $rayon), [single]($cy - $rayon), [single]($rayon * 2), [single]($rayon * 2))
    $points = New-Object 'System.Drawing.PointF[]' 10
    for ($k = 0; $k -lt 10; $k++) {
        $angle = ($k * [Math]::PI / 5) - ([Math]::PI / 2)
        $rad = if (($k % 2) -eq 0) { $rayon * 0.78 } else { $rayon * 0.34 }
        $points[$k] = New-Object System.Drawing.PointF ([single]($cx + $rad * [Math]::Cos($angle))), ([single]($cy + $rad * [Math]::Sin($angle)))
    }
    $g.FillPolygon($dore, $points)
    $fond.Dispose(); $dore.Dispose()
}

function Rect-Arrondi([single]$rx, [single]$ry, [single]$rw, [single]$rh, [single]$rr) {
    $chemin = New-Object System.Drawing.Drawing2D.GraphicsPath
    $dd = [single]($rr * 2)
    $chemin.AddArc($rx, $ry, $dd, $dd, [single]180, [single]90)
    $chemin.AddArc([single]($rx + $rw - $dd), $ry, $dd, $dd, [single]270, [single]90)
    $chemin.AddArc([single]($rx + $rw - $dd), [single]($ry + $rh - $dd), $dd, $dd, [single]0, [single]90)
    $chemin.AddArc($rx, [single]($ry + $rh - $dd), $dd, $dd, [single]90, [single]90)
    $chemin.CloseFigure()
    return $chemin
}

# Style copie sur l'encadre de Laink : meme largeur que la fiche du jeu, textes blancs,
# barre graduee 20 / 40 / 30 / 10 % (bronze / argent / or / diamant), etiquettes colorees.
function Dessiner($g) {
    $e = $script:etat
    $g.Clear([System.Drawing.Color]::FromArgb(0, 0, 0, 0))
    if (-not $e) { return }
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

    $blanc = New-Object System.Drawing.SolidBrush (Couleur '#ffffff')
    $corps = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb([int]$cfg.opacite, 17, 19, 20))
    $orange = New-Object System.Drawing.SolidBrush (Couleur '#f58c00')
    $gris = New-Object System.Drawing.SolidBrush (Couleur '#8a8a8a')
    $fmtG = New-Object System.Drawing.StringFormat ([System.Drawing.StringFormat]::GenericTypographic)
    $fmtC = New-Object System.Drawing.StringFormat ([System.Drawing.StringFormat]::GenericTypographic)
    $fmtC.Alignment = [System.Drawing.StringAlignment]::Center
    $fmtD = New-Object System.Drawing.StringFormat ([System.Drawing.StringFormat]::GenericTypographic)
    $fmtD.Alignment = [System.Drawing.StringAlignment]::Far

    # fond semi-transparent + en-tete orange
    $g.FillRectangle($corps, 0, 0, $LARGEUR, $HAUTEUR)
    $g.FillRectangle($orange, 0, 0, $LARGEUR, 28)

    # titre (blanc) a gauche
    $police = Nouvelle-Police 18 $true
    $g.DrawString($TXT.titre, $police, $blanc, 10, 5, $fmtG)
    $largeurTitre = $g.MeasureString($TXT.titre, $police, 1000, $fmtG).Width

    # logo Great One (si l'espece peut en avoir un), juste apres le titre
    $reserveLogo = 0
    if ($grandsUns.ContainsKey($e.nom)) {
        Dessiner-LogoGO $g ([single](10 + $largeurTitre + 8 + 12)) ([single]14) ([single]12)
        $reserveLogo = 32
    }

    # pourcentages (blancs) a droite, dans l'en-tete
    $noms = $AFFC
    $point = [string][char]0x00B7
    $morceaux = @()
    for ($i = 0; $i -lt 4; $i++) {
        $p = $e.probs[$RANGS[$i]]
        if ($e.zero) {
            $morceaux += ($noms[$i] + ' 0%')
        } elseif ($p -gt 0) {
            $pct = [Math]::Round($p * 100)
            $pctTxt = if ($pct -lt 1) { '<1' } else { [string]$pct }
            $morceaux += ($noms[$i] + ' ' + $pctTxt + '%')
        }
    }
    $ligne = $morceaux -join ('  ' + $point + '  ')
    $dispo = $LARGEUR - 10 - 10 - $largeurTitre - 20 - $reserveLogo
    $taille = 18
    $pf = Nouvelle-Police $taille $true
    while ($taille -gt 10 -and $g.MeasureString($ligne, $pf, 2000, $fmtG).Width -gt $dispo) {
        $pf.Dispose(); $taille = $taille - 1; $pf = Nouvelle-Police $taille $true
    }
    $g.DrawString($ligne, $pf, $blanc, (New-Object System.Drawing.RectangleF 0, (5 + (18 - $taille) / 2), ($LARGEUR - 10), 24), $fmtD)
    $pf.Dispose()

    # echelle de la barre comme dans le jeu : argent a 20 %, or a 60 %, diamant a 90 % de la plage de l'espece
    $s = $e.seuils
    $etendue = ($s['or'] - $s['argent']) / 0.4
    if ($etendue -le 0) { $etendue = 1 }
    $mini = $s['argent'] - 0.2 * $etendue
    $bx0 = 10.0; $bl = [double]($LARGEUR - 20)
    $F = { param($v) $t = ($v - $mini) / $etendue; if ($t -lt 0) { $t = 0 }; if ($t -gt 1) { $t = 1 }; [single]($bx0 + $t * $bl) }
    $fr = @(0.0, 0.2, 0.6, 0.9, 1.0)
    $pn = Nouvelle-Police 14 $true

    for ($i = 0; $i -lt 4; $i++) {
        $xa = [single]($bx0 + $fr[$i] * $bl); $xb = [single]($bx0 + $fr[$i + 1] * $bl)
        $pinceau = New-Object System.Drawing.SolidBrush (Couleur $couleurs[$RANGS[$i]])
        $g.FillRectangle($pinceau, $xa, [single]40, [single]($xb - $xa - 1), [single]11)
        $pinceau.Dispose()
    }

    # petits reperes et seuils chiffres (virgule francaise) sous la barre
    $valeurs = @($s['argent'], $s['or'], $s['diamant'])
    for ($i = 0; $i -lt 3; $i++) {
        $cx = [single]($bx0 + $fr[$i + 1] * $bl)
        $g.FillRectangle($gris, [single]($cx - 0.5), [single]58, [single]1, [single]4)
        $nbTxt = $valeurs[$i].ToString($cultureInv).Replace('.', $TXT.dec)
        $g.DrawString($nbTxt, $pn, $blanc, (New-Object System.Drawing.RectangleF ([single]($cx - 36)), 65, 72, 26), $fmtC)
    }

    # cadre blanc arrondi autour de la plage de score de l'animal
    if (-not $e.zero) {
    $xa = & $F $e.bas; $xb = & $F $e.haut
    $largeurCadre = [Math]::Max(6, ($xb - $xa)) + 2
    $stylo = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 2
    $chemin = Rect-Arrondi ($xa - 1) 37 $largeurCadre 19 3
    $g.DrawPath($stylo, $chemin)
    $chemin.Dispose(); $stylo.Dispose()
    }

    $police.Dispose(); $pn.Dispose()
    $blanc.Dispose(); $corps.Dispose(); $orange.Dispose(); $gris.Dispose()
}

$form = New-Object OverlayForm
$form.FormBorderStyle = 'None'
$form.ShowInTaskbar = $false
$form.StartPosition = 'Manual'
$form.Location = New-Object System.Drawing.Point $POSX, $POSY
$form.Size = New-Object System.Drawing.Size $LW, $LH
$form.TopMost = $true
$form.Show()
$hwnd = $form.Handle
[void][Win32]::ShowWindow($hwnd, 0)

Write-Host 'Etape 4/4 : fenetre de l''overlay creee'

function Afficher([bool]$oui) {
    if ($oui) {
        # HWND_TOPMOST, SWP_NOACTIVATE | SWP_SHOWWINDOW
        [void][Win32]::SetWindowPos($hwnd, [IntPtr]::new(-1), $POSX, $POSY, $LW, $LH, 0x50)
    } else {
        [void][Win32]::ShowWindow($hwnd, 0)
    }
    $script:visible = $oui
}

# Un score mal lu (chiffre manquant ou en trop) tombe en dehors de la plage de l'espece : on l'ecarte.
function Score-Plausible($nom, $bas, $haut) {
    if ($bas -gt $haut) { return $false }
    $sp = $especes[$nom]
    $etendue = ($sp['or'] - $sp['argent']) / 0.4
    if ($etendue -le 0) { return $true }
    $mini = $sp['argent'] - 0.2 * $etendue
    if ($bas -lt ($mini - 0.5 * $etendue)) { return $false }
    if ($haut -gt ($mini + 1.5 * $etendue)) { return $false }
    if (($haut - $bas) -gt $etendue) { return $false }
    return $true
}

# Lecture des chiffres du score par comparaison de formes (gabarits issus de vraies captures du jeu).
# Si la compilation echoue, $script:gabOK reste faux et l'ancienne lecture OCR est utilisee seule.
$script:gabOK = $false
try {
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Collections.Generic;
public class DigitReader {
    const int GW = 12;
    const int GH = 20;
    static readonly string[] Data = new string[] {
        "1|24|000000047994000025999999367999999999477899999999000038999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000002679973",
        "3|37|003689863000059999999600399997799950499810059993999600039994144100039993000000039980000000079930000156999700000599999700000169999810000000499981000000039994000000039994145100018999499810018997499970039994089997699970048999999600001589963000",
        "0|37|001569966300028999999950189999999997799973059999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999799973048999189999999997028999999840001569986300",
        "1|24|000000047994000025999999367999999999477899999999000038999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000002679973",
        "9|35|003699965000169999999830699996699993999920059996999700029999999600009999999700009999999700009999999700029999799985389999399999999999015899999999000000069999000000059999164100029999999700039999999950059996699996699993169999999710003699965000",
        "0|37|001589865100048999999840399999999994699981059999999930028999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999820007999999930028999699981059999399999999994048999999840001589965100",
        "5|36|499999999993499999999994499997433330499940000000499900000000499900000000499975552100499999999950499998999993499930169998122200009999000000009999000000009999000000009999377500009999999940009999599950059997189997799994017999999960000569996300",
        "7|38|699999999993899999999999244445899996000000299994000000089994000000299981000000499980000000499980000000899930000000999930000003999820000006999600000019999200000019998100000039997000000069997000000069994000000189992000000399970000000599920000",
        "6|37|001568986300018999999970399997999994699950079997999930028999999930001331999930000000999971000000999999998620999999999981999973479997999930007999999930007999999930007999999930007999999930007999699950059999399997999994016999999950001569986300",
        "1|22|000000258993000147999999369999999999477999999999000149999999000038999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000027999999000003689963",
        "6|35|001679976300038999999960699996699994999930069996999900039997999900001441999900000000999960000000999999998510999999999993999960189994999900029999999900009999999900009999999900009999999900039999999920059996499986699994038999999850001679996300",
        "0|35|003679965000038999999830499996699994999930069994999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999930059994699996699994038999999830003679975000",
        "8|38|001679864100018999999710079999999971399983039994499930029994499920029997399930029994079994379971049999999800008999999800049999999810199985379993499920029996699600029999999600029999799920029999499961039996199999999993039999999710001679974000",
        "0|37|001569966300048999999840399999999996999971059999999820007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999820007999999971059999399999999996048999999840001589986300",
        "5|36|499999999993499999999994499997433330499940000000499900000000499900000000499975552100499999999950499998999993499930169998122200009999000000009999000000009999000000009999377500009999999940009999599950059997189997799994017999999960000569996300",
        "7|38|699999999993899999999999244445899996000000299994000000089994000000299981000000499980000000499980000000899930000000999930000003999820000006999600000019999200000019998100000039997000000069997000000069994000000189992000000399970000000599920000",
        "6|37|001568986300018999999970399997999994699950079997999930028999999930001331999930000000999971000000999999998620999999999981999973479997999930007999999930007999999930007999999930007999999930007999699950059999399997999994016999999950001569986300",
        "1|22|000000258993000147999999369999999999477999999999000149999999000038999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000027999999000003689963",
        "1|23|000000026873000026999999034899999999699999999999001359999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000003699973",
        "2|37|001589986300048999999841089999699996499981039999499950007999499930007999133200028999000000039994000000089981000000799820000003999700000018999200000189993000001799960000006999810000059999300000399999000000499999866794999999999999479999999996",
        "0|35|003699975000169999999830799996899993999930069994999900029997999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900029997999930069994799996899993169999999830003699975000",
        "1|22|000000258996000147999999366999999999477999999999000269999999000039999999000039999999000039999999000039999999000039999999000039999999000039999999000039999999000039999999000039999999000039999999000039999999000039999999000039999999000014689766",
        "8|35|001679996300038999999961499996899994999950189999999930059999999900059999999930059997499960399994049999999980006999999980148999999981799960389996999920029999999900009999999900009999999900009999999950069999699996899996148999999961001679996300",
        "0|35|003679976300038999999960499996899994999930069997999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999930069997499996899994038999999850003679996100",
        "5|34|599999999994999999999995999986333331999920000000999600000000999500000000999965222100999999999951999998899996899841159999122100029999000000029999000000029999000000029999377300029999999920029999999940029999399986589995038999999961002689986200",
        "1|24|000000359994000048999999367999999999477899999999000038999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000002679973",
        "7|32|688666666986999999999999688667999999000000099999000000099999000000099995000000099993000000699982000003999970000009999910000029999910000059999400000059999400000169999300000299998000000499998000000899996000004999981000004999950000003688620000",
        "0|38|001679976100039999999940199999999993799983059997999920029999999920029999999920029999999920029999999920029999999920029999999920029999999920029999999920029999999920029999999920029999999920029999699983059996199999999993039999999830001689976100",
        "2|37|001569965100048999999840499996999981999930189994999810039994999700039994353200089993000000189980000000499970000000799930000006999810000029998200000179995000001799951000006999600000059999000000799996000000999999966661999999999999699999999864",
        "6|37|001569986300048999999970399999999994699950079999999930028999999930001331999930000000999983000000999999998620999999999981999973479997999930007999999930007999999930007999999930007999999930007999799950059999399997999994016999999950001569997300",
        "0|37|001569985100048999999840399999999993799950179994999810018999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999820007999799950179994399997999993048999999840001589985100",
        "5|34|599999999994999999999995999986333331999920000000999600000000999500000000999965222100999999999951999998899996899841159999122100029999000000029999000000029999000000029999377300029999999920029999999940029999399986589995038999999961002689986200",
        "1|23|000000046873000026999999046899999999699999999999001359999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000005699973",
        "6|35|003699996300169999999830499996699994999960059999999930029999999900003661999920000000999962000000999999998510999999999993999983069999999920009999999900009999999900009999999900009999999920009999999950059999499996699994169999999830003899976100",
        "0|37|003799986200079999999840499999999996799981059999999930028999999930028999999930039999999930039999999930039999999930039999999930039999999930039999999930039999999930039999999930028999999930039999799981059999399999999996048999999840001699985100",
        "2|38|001679976100049999999930699999999990999930389993999920039994999920039994363200189991000000299990000000799940000002899930000005999700000039998100000189993000001799940000007999400000049997000000799997000000999999866661999999999997699999999964",
        "4|38|000000379710000002999940000018999940000039999940000079999940000289999940001899999940007999999940008999999940059961799940399920499940799920299940999920799950999999999997999999999999166667999994000000499940000000299940000000499940000000179730",
        "0|37|002689985100048999999840499997999981999930179994999810018994999700007999999700007997999700007994999700007994999700007994999700007994999700007994999700007994999700007994999700007994999810018994999930179994499996999981048999999840002689985100",
        "6|33|002679976200169999999961599986689997999920029999999920029999999920002351999920000000999961000000999999999520999997799982999950059999999920029999999920029999999920029999999920029999999920029999999920029999599984489995169999999961002689986200",
        "5|36|499999999993499999999994699997633530799940000000999900000000999900000000699975554100499999999950599999999993899931169998122200009999000000009999000000009999000000009999377500009999999940009999599950059997289997799994028999999960000579996300",
        "0|35|003679976100038999999960499996899994999930069997999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999930059997499996699994038999999850003679996100",
        "7|33|466666666774999999999999479666999999000000189999000000079995000000079994000000189994000000599970000002999920000005999810000018999500000029999500000029999200000059999000000189999000000499994000000999982000000999970000004999950000002689610000",
        "0|37|001569966300048999999950499999999996999971159999999820007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999700007999999820007999999971059999499999999996048999999840001589986300",
        "6|37|002589865100059999999840399999699994499980039999499930028999499930002461499930000000499971000000999999998300999999999971999994079997999930039999999930039999999930039999999930039999799930039999499970039999399997699993048999999830001589965100",
        "7|36|799999999997999999999999244446899999000000299998000000199994000000199982000000599980000000699980000000799960000003999930000003999930000008999700000018999200000049997100000059995000000099995000000099993000000299990000000599950000001899810000",
        "1|23|000000046873000026999999046899999999699999999999001359999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000005699973",
        "6|35|003699996300169999999830499996699994999960059999999930029999999900003661999920000000999962000000999999998510999999999993999983069999999920009999999900009999999900009999999900009999999920009999999950059999499996699994169999999830003899976100",
        "0|37|003799986200079999999840499999999996799981059999999930028999999930028999999930039999999930039999999930039999999930039999999930039999999930039999999930039999999930039999999930028999999930039999799981059999399999999996048999999840001699985100",
        "2|38|001679976100049999999930699999999990999930389993999920039994999920039994363200189991000000299990000000799940000002899930000005999700000039998100000189993000001799940000007999400000049997000000799997000000999999866661999999999997799999999964",
        "4|38|000000379710000002999940000018999940000039999940000079999940000289999940001899999940007999999940008999999940059961799940399920499940799920299940999920799950999999999997999999999999166667999994000000499940000000299940000000499940000000179730",
        "0|37|002689985100048999999840499997999981999930179994999810018994999700007999999700007999999700007999999700007994999700007994999700007994999700007994999700007994999700007994999700007994999810018994999930179994499996999981048999999840002689985100",
        "6|33|002679976200169999999961599986689997999920029999999920029999999920002351999920000000999961000000999999999520999997799982999950059999999920029999999920029999999920029999999920029999999920029999999920029999599984489995169999999961002689986200",
        "1|24|000000359996000258999999367999999999478999999999000138999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000002679973",
        "3|37|003799963000079999999600399999799950699810059993999600039994145100039993000000039980000000189930000156999700000599999700000389999810000000499981000000039994000000039996145100039999499820039997499970039994089997699970048999999600001699963000",
        "0|37|001569986300048999999950399999999997999973059999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999930007999999973059999399999999997028999999840001589986300",
        "1|24|000000047996000048999999367999999999477899999999000038999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000008999999000002679973",
        "8|37|001589965100048999999810089999699993499981039996499950039999499930018999499970039996089993059993039999999810039999999700059999999840189994059994499810018999699700007999999700007999799810007999499970039999189997699994048999999840001589965100",
        "0|37|003689965100079999999840499999999994999971059999999810039999999700039999999700039999999700039999999700039999999700039999999700039999999700039999999700039999999700039999999700039999999810039999999971059997499999999994059999999840001589965100",
        "6|33|002679976200169999999961599986689997999920029999999920029999999920002351999920000000999961000000999999999520999997799982999950059999999920029999999920029999999920029999999920029999999920029999999920029999599984489995169999999961002689986200",
        "2|37|002689965100048999999840699996999980999930189981999700039994999700059994353100089981000000399980000000499970000002999930000018999600000049997100000189993000002899951000006999500000059999000000799994000000999999866661999999999997699999999863",
        "1|22|000000258996000147999999366999999999477799999999000049999999000005999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000003689963",
        "0|35|003699975000169999999830799996899993999930069994999900029997999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900029997999930069994799996699993169999999830003699975000",
        "3|37|003689963000059999999610499999999970999930179994999700039994145100039994000000039980000000189950000028999810000299999700000159999930000000499993000000039997000000007999146300007999999820007999699971039997189999999971028999999610001589983000",
        "1|22|000000258996000147999999366999999999477799999999000049999999000005999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000004999999000003689963",
        "0|35|003699975000169999999830799996899993999930069994999900029996999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900009999999900029997999930069994799996699993169999999830003699975000",
        "6|33|002679976200169999999961599986689997999920029999999920029999999920002351999920000000999961000000999999999520999997799982999950059999999920029999999920029999999920029999999920029999999920029999999920029999599984489995169999999961002689986200"
    };
    static List<float[]> Tv;
    static List<char> Tc;
    static List<double> Tr;
    static void Init() {
        if (Tv != null) return;
        List<float[]> v = new List<float[]>();
        List<char> c = new List<char>();
        List<double> r = new List<double>();
        foreach (string s in Data) {
            string[] p = s.Split('|');
            c.Add(p[0][0]);
            r.Add(int.Parse(p[1]) / 100.0);
            float[] f = new float[GW * GH];
            for (int i = 0; i < f.Length; i++) f[i] = (p[2][i] - '0') / 9.0f;
            v.Add(f);
        }
        Tc = c; Tr = r; Tv = v;
    }
    static float[] Norm(bool[] ink, int W, int s, int e, int y0, int y1) {
        int w = e - s + 1;
        int h = y1 - y0 + 1;
        float[] o = new float[GW * GH];
        for (int cy = 0; cy < GH; cy++) {
            double ya = cy * (double)h / GH;
            double yb = (cy + 1) * (double)h / GH;
            for (int cx = 0; cx < GW; cx++) {
                double xa = cx * (double)w / GW;
                double xb = (cx + 1) * (double)w / GW;
                double tot = 0, wt = 0;
                for (int y = (int)ya; y < (int)Math.Ceiling(yb); y++) {
                    double fy = Math.Min(y + 1, yb) - Math.Max(y, ya);
                    for (int x = (int)xa; x < (int)Math.Ceiling(xb); x++) {
                        double fx = Math.Min(x + 1, xb) - Math.Max(x, xa);
                        if (ink[(y0 + y) * W + s + x]) tot += fx * fy;
                        wt += fx * fy;
                    }
                }
                o[cy * GW + cx] = wt > 0 ? (float)(tot / wt) : 0f;
            }
        }
        return o;
    }
    public static string Detail = "";
    // retourne par exemple "57-61" ou "6", ou null si la lecture n'est pas sure
    public static string Read(Bitmap bmp, int thr) {
        Detail = "";
        try {
            Init();
            int W = bmp.Width, H = bmp.Height;
            bool[] ink = new bool[W * H];
            BitmapData bd = bmp.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            try {
                byte[] raw = new byte[bd.Stride * H];
                System.Runtime.InteropServices.Marshal.Copy(bd.Scan0, raw, 0, raw.Length);
                for (int y = 0; y < H; y++) {
                    int row = y * bd.Stride;
                    for (int x = 0; x < W; x++) {
                        int b = raw[row + 4 * x], g = raw[row + 4 * x + 1], r = raw[row + 4 * x + 2];
                        ink[y * W + x] = (b >= thr && g >= thr && r >= thr);
                    }
                }
            } finally { bmp.UnlockBits(bd); }
            bool[] cols = new bool[W];
            for (int x = 0; x < W; x++)
                for (int y = 0; y < H; y++) if (ink[y * W + x]) { cols[x] = true; break; }
            List<int[]> gs = new List<int[]>();
            int i = 0;
            while (i < W) {
                if (!cols[i]) { i++; continue; }
                int s = i, vide = 0, e = i;
                while (i < W && vide < 2) {
                    if (cols[i]) { vide = 0; e = i; } else vide++;
                    i++;
                }
                int y0 = H, y1 = -1;
                for (int x = s; x <= e; x++)
                    for (int y = 0; y < H; y++)
                        if (ink[y * W + x]) { if (y < y0) y0 = y; if (y > y1) y1 = y; }
                gs.Add(new int[] { s, e, y0, y1 });
            }
            if (gs.Count == 0) { Detail = "vide"; return null; }
            int hm = 0;
            foreach (int[] g in gs) {
                int h = g[3] - g[2] + 1, w = g[1] - g[0] + 1;
                if (w <= 0.55 * h && h > hm) hm = h;
            }
            if (hm < 0.3 * H) { Detail = "trop petit"; return null; }
            // type de chaque groupe : chiffre (c), tiret (-) ou autre (x)
            char[] kind = new char[gs.Count];
            int last = -1;
            for (int k = 0; k < gs.Count; k++) {
                int[] g = gs[k];
                int h = g[3] - g[2] + 1, w = g[1] - g[0] + 1;
                if (h >= 0.85 * hm && w <= 0.55 * h) { kind[k] = 'c'; last = k; }
                else if (h < 0.5 * hm) kind[k] = '-';
                else kind[k] = 'x';
            }
            if (last < 0 || kind[0] != 'c') { Detail = "pas de chiffre"; return null; }
            string res = "";
            for (int k = 0; k <= last; k++) {
                if (kind[k] == 'x') { Detail = "groupe inconnu"; return null; }
                if (kind[k] == '-') { res += "-"; continue; }
                int[] g = gs[k];
                float[] v = Norm(ink, W, g[0], g[1], g[2], g[3]);
                double ratio = (g[1] - g[0] + 1) / (double)(g[3] - g[2] + 1);
                double d1 = 1e9, d2 = 1e9;
                char c1 = '?';
                for (int t = 0; t < Tv.Count; t++) {
                    double d = 30.0 * Math.Abs(ratio - Tr[t]);
                    float[] tv = Tv[t];
                    for (int j = 0; j < v.Length; j++) d += Math.Abs(v[j] - tv[j]);
                    if (d < d1) {
                        if (Tc[t] != c1) d2 = d1;
                        d1 = d; c1 = Tc[t];
                    } else if (Tc[t] != c1 && d < d2) d2 = d;
                }
                Detail += c1 + ":" + d1.ToString("0.0") + "/" + d2.ToString("0.0") + " ";
                if (d1 > 30.0 || d2 - d1 < 4.0) return null;
                res += c1;
            }
            return res;
        } catch (Exception ex) { Detail = "erreur " + ex.Message; return null; }
    }
}

'@
    $script:gabOK = $true
} catch { $script:gabOK = $false }

function Lire-Score-Gabarits {
    if (-not $script:gabOK) { return $null }
    try {
        $img = Capturer $cfg.zone_score 4
        try { $t1 = [DigitReader]::Read($img, [int]$cfg.seuil_blanc) } finally { $img.Dispose() }
        if (-not $t1) { return $null }
        Start-Sleep -Milliseconds 50
        $img = Capturer $cfg.zone_score 4
        try { $t2 = [DigitReader]::Read($img, [int]$cfg.seuil_blanc) } finally { $img.Dispose() }
        if ($t1 -ne $t2) { return $null }
        if ($t1 -match '^(\d{1,3})-(\d{1,3})$') { return ,@([int]$Matches[1], [int]$Matches[2]) }
        if ($t1 -match '^(\d)$') { return ,@([int]$Matches[1], [int]$Matches[1]) }
    } catch { }
    return $null
}

# Verification des chiffres lus par la forme des glyphes : dans cette police le "1" est nettement plus etroit que les autres
# chiffres. L'OCR confond parfois 7 et 1 (57 lu 51) de facon systematique ; ici on compare avec la largeur reelle.
$script:verifCle = ''; $script:verifRes = $null; $script:verifT = [datetime]'2000-01-01'
function Verifier-Chiffres($score) {
    if ($null -eq $score -or $score.Count -lt 2) { return $score }
    if ($score[0] -ne [Math]::Floor($score[0]) -or $score[1] -ne [Math]::Floor($score[1])) { return $score }
    $cle = [string][int]$score[0] + '|' + [string][int]$score[1]
    if ($cle -eq $script:verifCle -and ((Get-Date) - $script:verifT).TotalSeconds -lt 2) { return $script:verifRes }
    $res = $score
    try {
        $attendu = ([string][int]$score[0] + [string][int]$score[1]).ToCharArray()
        $img = Capturer $cfg.zone_score 4
        try {
            $bin = [ImageTools]::TexteClair($img, [int]$cfg.seuil_blanc)
            try {
                $w = $bin.Width; $h = $bin.Height
                $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
                $data = $bin.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
                try {
                    $octets = New-Object 'byte[]' ($data.Stride * $h)
                    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $octets, 0, $octets.Length)
                    $stride = $data.Stride
                } finally { $bin.UnlockBits($data) }
            } finally { $bin.Dispose() }
        } finally { $img.Dispose() }
        $ymin = New-Object 'int[]' $w; $ymax = New-Object 'int[]' $w
        for ($x = 0; $x -lt $w; $x++) { $ymin[$x] = -1; $ymax[$x] = -1 }
        for ($y = 0; $y -lt $h; $y++) {
            $ligne = $y * $stride
            for ($x = 0; $x -lt $w; $x++) {
                if ($octets[$ligne + 4 * $x] -lt 128) {
                    if ($ymin[$x] -lt 0) { $ymin[$x] = $y }
                    $ymax[$x] = $y
                }
            }
        }
        # glyphes = groupes de colonnes separes par au moins 2 colonnes vides
        $glyphes = New-Object System.Collections.ArrayList
        $x = 0
        while ($x -lt $w) {
            if ($ymin[$x] -lt 0) { $x++; continue }
            $x0 = $x; $x1 = $x; $y0 = $ymin[$x]; $y1 = $ymax[$x]; $vide = 0
            while ($x -lt $w -and $vide -lt 2) {
                if ($ymin[$x] -ge 0) {
                    $vide = 0; $x1 = $x
                    if ($ymin[$x] -lt $y0) { $y0 = $ymin[$x] }
                    if ($ymax[$x] -gt $y1) { $y1 = $ymax[$x] }
                } else { $vide++ }
                $x++
            }
            [void]$glyphes.Add(@($x0, $x1, $y0, $y1))
        }
        $hMax = 0
        foreach ($g in $glyphes) { if (($g[3] - $g[2] + 1) -gt $hMax) { $hMax = $g[3] - $g[2] + 1 } }
        $chiffres = @($glyphes | Where-Object { ($_[3] - $_[2] + 1) -ge (0.6 * $hMax) })
        if ($hMax -ge 20 -and $chiffres.Count -eq $attendu.Length) {
            $change = $false
            for ($i = 0; $i -lt $chiffres.Count; $i++) {
                $g = $chiffres[$i]
                $ratio = ($g[1] - $g[0] + 1) / [double]($g[3] - $g[2] + 1)
                $etroit = ($ratio -lt 0.30)
                if ($attendu[$i] -eq '1' -and -not $etroit) { $attendu[$i] = '7'; $change = $true }
                elseif ($attendu[$i] -ne '1' -and $etroit) { $attendu[$i] = '1'; $change = $true }
            }
            if ($change) {
                $n1 = ([string][int]$score[0]).Length
                $s = -join $attendu
                $lo = [double]::Parse($s.Substring(0, $n1), $cultureInv)
                $hi = [double]::Parse($s.Substring($n1), $cultureInv)
                if ($lo -le $hi -and (Score-Plausible $script:nomCourant $lo $hi)) {
                    Write-Host ('Chiffres corriges par la forme : ' + $score[0] + ' - ' + $score[1] + ' -> ' + $lo + ' - ' + $hi)
                    $res = @($lo, $hi)
                }
            }
        }
    } catch { }
    $script:verifCle = $cle; $script:verifRes = $res; $script:verifT = Get-Date
    return $res
}

# Quand le score n'est pas lu, on garde quelques captures dans le dossier debug (6 au maximum)
$script:nEchecsImg = 0
$script:nLogLigne = 0
$script:nLogComp = 0
function Enregistrer-Echec {
    if ($script:nEchecsImg -ge 6) { return }
    try {
        $script:nEchecsImg = $script:nEchecsImg + 1
        $num = $script:nEchecsImg
        $dbg = Join-Path $dossier 'debug'
        New-Item -ItemType Directory -Force -Path $dbg | Out-Null
        $fiche = Capturer @(1460, 205, 380, 180) 1
        $fiche.Save((Join-Path $dbg ("echec_{0}_fiche.png" -f $num)))
        $fiche.Dispose()
        $zone = Capturer $cfg.zone_score ([int]$cfg.echelle)
        $zone.Save((Join-Path $dbg ("echec_{0}_score.png" -f $num)))
        $blanc = [ImageTools]::TexteClair($zone, [int]$cfg.seuil_blanc)
        $blanc.Save((Join-Path $dbg ("echec_{0}_score_blanc.png" -f $num)))
        $texteBlanc = Lire-Texte $blanc
        $texteBrut = Lire-Texte $zone
        $blanc.Dispose(); $zone.Dispose()
        Write-Host ("  -> capture {0} enregistree dans debug. Lu en blanc : '{1}' | brut : '{2}'" -f $num, $texteBlanc, $texteBrut)
    } catch {
        Write-Host ('  -> capture de diagnostic impossible : ' + $_)
    }
}

function Rendre-Overlay {
    $bmp = New-Object System.Drawing.Bitmap $LARGEUR, $HAUTEUR, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try { Dessiner $g } catch { Write-Host ('Erreur de dessin : ' + $_) } finally { $g.Dispose() }
    if ($LW -ne $LARGEUR -or $LH -ne $HAUTEUR) {
        $grand = New-Object System.Drawing.Bitmap $LW, $LH, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g2 = [System.Drawing.Graphics]::FromImage($grand)
        $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g2.DrawImage($bmp, 0, 0, $LW, $LH)
        $g2.Dispose(); $bmp.Dispose(); $bmp = $grand
    }
    $code = [Layered]::Render($hwnd, $bmp, $POSX, $POSY)
    if ($code -ne 0) { Write-Host ('Affichage impossible (code Windows ' + $code + ')') }
    $bmp.Dispose()
}


# ---------------------------------------------------------------- Ecran de recolte (mode challenge)
# Quand tu ramasses un animal, le jeu affiche l'ecran du trophee avec la vraie medaille (tir rate compris).
# Le trophee n'est compte que si tu le valides (Entree = accepter, H = mettre de cote, Y = empailler) ; Echap = retour : rien n'est compte.
# Le resultat est ecrit dans recolte.txt (espece|rang|score), lu par le suivi.
$fichierRecolte = Join-Path $dossier 'recolte.txt'
$fichierEcranRec = Join-Path $dossier 'recolte_ecran.txt'
$fichierReglages = Join-Path $dossier 'suivi_reglages.json'
$zoneBasRec = @(940, 1022, 950, 36)
$zoneRangRec = @(205, 760, 300, 38)
$zoneEvalRec = @(440, 800, 90, 36)
$zoneNomRec = @(55, 82, 520, 52)
$script:recTextes = ''
$script:recActif = $false
$script:recDepuis = [DateTime]::MinValue
$script:recDernierTest = [DateTime]::MinValue
$script:recDernierFlag = [DateTime]::MinValue
$script:recAbsent = 0
$script:recRang = $null; $script:recScore = ''; $script:recEsp = $null
$script:recTouche = ''
$script:recChallenge = $false
$script:recLuReglages = [DateTime]::MinValue
try { Set-Content -Path $fichierEcranRec -Value '0' -Encoding ASCII } catch { }

function Challenge-Actif {
    $maintenant = Get-Date
    if (($maintenant - $script:recLuReglages).TotalSeconds -ge 3) {
        $script:recLuReglages = $maintenant
        $script:recChallenge = $false
        try { if ((Test-Path $fichierReglages) -and ((Get-Content $fichierReglages -Raw) -match '"challenge"\s*:\s*true')) { $script:recChallenge = $true } } catch { }
    }
    return $script:recChallenge
}

function Ecran-Recolte {
    $imgBas = Capturer $zoneBasRec 2
    try { $nBas = Normaliser (Lire-Texte $imgBas) } finally { $imgBas.Dispose() }
    return (($nBas -match 'accep') -and ($nBas -match 'retour|back|return'))
}

# photo brute d'une zone de l'ecran (rapide) : elle est lue ensuite, meme si l'ecran de recolte est deja ferme
function Photo-Zone($zr) {
    $brut = New-Object System.Drawing.Bitmap (Pt $zr[2]), (Pt $zr[3])
    $gp = [System.Drawing.Graphics]::FromImage($brut)
    $gp.CopyFromScreen((Pt $zr[0]), (Pt $zr[1]), 0, 0, $brut.Size)
    $gp.Dispose()
    if ($brut.Width -eq [int]$zr[2] -and $brut.Height -eq [int]$zr[3]) { return $brut }
    # autre resolution : on ramene la photo a la taille de reference (1920x1080)
    $ph = New-Object System.Drawing.Bitmap ([int]$zr[2]), ([int]$zr[3])
    $gp = [System.Drawing.Graphics]::FromImage($ph)
    $gp.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gp.DrawImage($brut, 0, 0, $ph.Width, $ph.Height)
    $gp.Dispose(); $brut.Dispose()
    $ph
}
function Echelle-Photo($ph, [int]$ech) {
    $marge = 12
    $dst = New-Object System.Drawing.Bitmap ($ph.Width * $ech + 2 * $marge), ($ph.Height * $ech + 2 * $marge)
    $gd = [System.Drawing.Graphics]::FromImage($dst)
    $gd.Clear($ph.GetPixel(0, 0))
    $gd.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gd.DrawImage($ph, $marge, $marge, $ph.Width * $ech, $ph.Height * $ech)
    $gd.Dispose()
    $dst
}
function Texte-Photo($ph, [int]$ech, [bool]$blanc) {
    $im = Echelle-Photo $ph $ech
    try {
        if ($blanc) {
            $bn = [ImageTools]::TexteClair($im, [int]$cfg.seuil_blanc)
            try { return (Lire-Texte $bn) } finally { $bn.Dispose() }
        }
        return (Lire-Texte $im)
    } finally { $im.Dispose() }
}

function Rang-Photo($ph) {
    foreach ($bl in $false, $true) {
        $nRang = Normaliser (Texte-Photo $ph 3 $bl)
        if ($nRang -ne '') { $script:recTextes = $script:recTextes + ' rang:' + $nRang }
        if ($nRang -match 'diam') { return 0 }
        if ($nRang -match 'arg|silv') { return 2 }
        if ($nRang -match 'bron') { return 3 }
        if ($nRang -match 'gold|^o?r$') { return 1 }
    }
    return $null
}
# mot de la medaille trop court pour etre lu par l'OCR ("OR") : on mesure la largeur du texte clair (OR ~ 30 px, les autres mots 60 px et plus)
function Rang-Largeur($ph) {
    $xmin = 9999; $xmax = -1
    for ($xx = 0; $xx -lt $ph.Width; $xx++) {
        $n = 0
        for ($yy = 0; $yy -lt $ph.Height; $yy += 2) {
            $c = $ph.GetPixel($xx, $yy)
            if (($c.R + $c.G + $c.B) -gt 450) { $n++ }
        }
        if ($n -ge 2) { if ($xx -lt $xmin) { $xmin = $xx }; if ($xx -gt $xmax) { $xmax = $xx } }
    }
    if ($xmax -lt 0) { return $null }
    $larg = $xmax - $xmin + 1
    $script:recTextes = $script:recTextes + (' larg:' + $larg)
    if ($larg -ge 8 -and $larg -le 46) { return 1 }
    return $null
}
function Score-Photo($ph) {
    $mEval = [regex]::Match((Texte-Photo $ph 3 $false), '\d{2,3}\s*[.,]\s*\d{2}')
    if ($mEval.Success) { return ($mEval.Value -replace '\s', '' -replace ',', '.') }
    return ''
}
function Espece-Photo($ph) {
    foreach ($v in @(@(2, $false), @(3, $false), @(3, $true))) {
        $brutNom = Texte-Photo $ph ([int]$v[0]) ([bool]$v[1])
        $nNom = Normaliser $brutNom
        if ($nNom -ne '') { $script:recTextes = $script:recTextes + ' nom:' + $nNom }
        $r = Trouver-Espece $brutNom
        if ($r) { return $r }
    }
    return $null
}
function Liberer-Photos {
    foreach ($k in @('rang', 'eval', 'nom1', 'nom2')) { if ($script:recPhotos[$k]) { $script:recPhotos[$k].Dispose() } }
    $script:recPhotos = @{}
}
$script:recPhotos = @{}

# lit ce qui n'est pas encore lu a partir des photos
function Completer-Lecture([bool]$final) {
    if ($null -eq $script:recRang -and $script:recPhotos['rang']) { $script:recRang = Rang-Photo $script:recPhotos['rang'] }
    # mot illisible : un mot tres court ne peut etre que "OR"
    if ($final -and $null -eq $script:recRang -and $script:recPhotos['rang']) { $script:recRang = Rang-Largeur $script:recPhotos['rang'] }
    if ($script:recScore -eq '' -and $script:recPhotos['eval']) { $script:recScore = Score-Photo $script:recPhotos['eval'] }
    if ($null -eq $script:recEsp) {
        $script:inconnu = ''
        if ($script:recPhotos['nom2']) { $script:recEsp = Espece-Photo $script:recPhotos['nom2'] }
        if ($final -and $null -eq $script:recEsp -and $script:recPhotos['nom1']) { $script:recEsp = Espece-Photo $script:recPhotos['nom1'] }
    }
}

# empreinte rapide d'une photo : sert a voir si l'ecran affiche un autre animal
function Empreinte-Photo($ph) {
    $som = 0L
    for ($yy = 0; $yy -lt $ph.Height; $yy += 3) {
        for ($xx = 0; $xx -lt $ph.Width; $xx += 3) {
            $c = $ph.GetPixel($xx, $yy)
            $som = ($som * 31 + $c.R + 3 * $c.G + 7 * $c.B) % 2147483629
        }
    }
    return $som
}

function Demarrer-Recolte($maintenant) {
    $script:recActif = $true
    $script:recDepuis = $maintenant
    $script:recRang = $null; $script:recScore = ''; $script:recEsp = $null
    $script:recTouche = ''
    $script:recToucheQuand = [DateTime]::MinValue
    $script:recDernierFlag = $maintenant
    # signale tout de suite au suivi de cacher sa bande (rafraichi ensuite : s'il disparait, la bande revient)
    try { Set-Content -Path $fichierEcranRec -Value '1' -Encoding ASCII } catch { }
    Liberer-Photos
    # photos immediates : la medaille et le score ne sont jamais recouverts
    $script:recPhotos['rang'] = Photo-Zone $zoneRangRec
    $script:recPhotos['eval'] = Photo-Zone $zoneEvalRec
    $script:recPhotos['nom1'] = Photo-Zone $zoneNomRec
    $script:recTextes = ''
    $script:recSig = Empreinte-Photo $script:recPhotos['eval']
    if ($script:visible) {
        $script:candidat = ''; $script:nCandidat = 0; $script:dernier = ''; $script:echecs = 0
        Afficher $false
    }
}

# fin de l'ecran de recolte : le trophee est compte seulement s'il a ete valide (Entree, H, Y)
function Terminer-Recolte {
    if ($script:recTouche -eq 'ok') {
        Completer-Lecture $true
        $ok = ($null -ne $script:recRang -and $script:recEsp)
        # journal de lecture (recolte_log.txt) : sert a comprendre les trophees rates ; photos gardees si la lecture a echoue
        try {
            Add-Content -Path (Join-Path $dossier 'recolte_log.txt') -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' | espece=' + $script:recEsp + ' | rang=' + $script:recRang + ' | score=' + $script:recScore + ' |' + $script:recTextes) -Encoding ASCII
            if (-not $ok) {
                $dd = Join-Path $dossier 'debug'
                if (-not (Test-Path $dd)) { [void](New-Item -ItemType Directory -Path $dd) }
                $st = Get-Date -Format 'HHmmss'
                foreach ($k in @('rang', 'eval', 'nom1', 'nom2')) { if ($script:recPhotos[$k]) { $script:recPhotos[$k].Save((Join-Path $dd ('recolte_' + $st + '_' + $k + '.png'))) } }
            }
        } catch { }
        if ($null -ne $script:recRang -and $script:recEsp) {
            if ($script:recRang -le 3) {
                $ligne = (Get-Date -Format 'yyyyMMddHHmmss') + '|' + $script:recEsp + '|' + $script:recRang + '|' + $script:recScore
                Add-Content -Path $fichierRecolte -Value $ligne -Encoding ASCII
                Write-Host ('Trophee valide : ' + $script:recEsp + ' rang ' + $script:recRang + ' score ' + $script:recScore)
            } else {
                Write-Host ('Trophee valide sans medaille : ' + $script:recEsp)
            }
        } else {
            Write-Host ('Trophee valide mais ecran illisible (espece=' + $script:recEsp + ' rang=' + $script:recRang + ')')
        }
    } else {
        Write-Host 'Ecran de recolte ferme sans valider : rien compte.'
    }
    Liberer-Photos
    $script:recActif = $false
}

function Surveiller-Recolte {
    $maintenant = Get-Date
    if ($script:recActif) {
        # touche pressee pendant que l'ecran est ouvert : la derniere compte (0x8001 = enfoncee ou pressee depuis le dernier appel)
        foreach ($t in @(@(0x0D, 'ok'), @(0x48, 'ok'), @(0x59, 'ok'), @(0x1B, 'retour'))) {
            if (([Win32]::GetAsyncKeyState([int]$t[0]) -band 0x8001) -ne 0) {
                if ($script:recTouche -ne [string]$t[1]) { $script:recToucheQuand = $maintenant }
                $script:recTouche = [string]$t[1]
            }
        }
    }
    if (-not (Challenge-Actif)) {
        if ($script:recActif) { $script:recActif = $false; Liberer-Photos; try { Set-Content -Path $fichierEcranRec -Value '0' -Encoding ASCII } catch { } }
        return $false
    }
    $delai = if ($script:recActif) { 150 } else { 250 }
    if (($maintenant - $script:recDernierTest).TotalMilliseconds -lt $delai) { return $script:recActif }
    $script:recDernierTest = $maintenant
    $present = Ecran-Recolte
    if ($present) {
        $script:recAbsent = 0
        if (-not $script:recActif) {
            Demarrer-Recolte $maintenant
        } elseif ($script:recTouche -eq 'ok' -and ($maintenant - $script:recToucheQuand).TotalMilliseconds -gt 500) {
            # l'ecran est encore la apres la validation : si c'est un autre animal (animaux ramasses a la suite), on enchaine
            $phNouv = Photo-Zone $zoneEvalRec
            try { $sigNouv = Empreinte-Photo $phNouv } finally { $phNouv.Dispose() }
            if ($sigNouv -ne $script:recSig) {
                Terminer-Recolte
                Demarrer-Recolte $maintenant
            }
        }
        if (($maintenant - $script:recDernierFlag).TotalSeconds -ge 5) {
            $script:recDernierFlag = $maintenant
            try { Set-Content -Path $fichierEcranRec -Value '1' -Encoding ASCII } catch { }
        }
        # 2e photo du nom une fois la bande cachee (elle recouvre le haut de l'ecran)
        if (-not $script:recPhotos['nom2'] -and ($maintenant - $script:recDepuis).TotalMilliseconds -gt 350) {
            $script:recPhotos['nom2'] = Photo-Zone $zoneNomRec
        }
        Completer-Lecture $false
    } elseif ($script:recActif) {
        $script:recAbsent = $script:recAbsent + 1
        if ($script:recAbsent -ge 2) {
            try { Set-Content -Path $fichierEcranRec -Value '0' -Encoding ASCII } catch { }
            Terminer-Recolte
        }
    }
    return $script:recActif
}

# Menu pause du jeu (carte, inventaire...) : on lit les noms du menu de gauche ; le suivi affiche alors
# son bouton "Options" (etat ecrit dans pause_ecran.txt, rafraichi toutes les 3 s).
$fichierPause = Join-Path $dossier 'pause_ecran.txt'
$zoneMenuPause = @(40, 270, 180, 280)
$script:pauseDernierTest = [DateTime]::MinValue
$script:pauseEcrit = [DateTime]::MinValue
$script:pauseEtat = ''
function Menu-Pause-Ouvert {
    foreach ($mode in 1, 0) {
        $img = Capturer $zoneMenuPause 2
        try {
            if ($mode -eq 0) {
                $bin = [ImageTools]::TexteClair($img, [int]$cfg.seuil_blanc)
                try { $lu = Lire-Texte $bin } finally { $bin.Dispose() }
            } else { $lu = Lire-Texte $img }
        } finally { $img.Dispose() }
        $nl = Normaliser $lu
        $nb = 0
        foreach ($mot in @('inventai', 'inventor', 'competen', 'skills', 'talent', 'codex')) { if ($nl -match $mot) { $nb++ } }
        if ($nb -ge 2) { return $true }
    }
    return $false
}
function Surveiller-Pause {
    $maintenant = Get-Date
    if (($maintenant - $script:pauseDernierTest).TotalMilliseconds -lt 250) { return }
    $script:pauseDernierTest = $maintenant
    $etat = '0'
    if (Menu-Pause-Ouvert) { $etat = '1' }
    if ($etat -ne $script:pauseEtat -or ($maintenant - $script:pauseEcrit).TotalSeconds -ge 3) {
        $script:pauseEtat = $etat; $script:pauseEcrit = $maintenant
        try { Set-Content -Path $fichierPause -Value $etat -Encoding ASCII } catch { }
    }
}
try { Set-Content -Path $fichierPause -Value '0' -Encoding ASCII } catch { }

# Le jeu est-il la fenetre active ? (nom du processus : "processus_jeu" de suivi.json, "theHunter" par defaut)
$nomProcessus = 'theHunter'
try {
    $fSuivi = Join-Path $dossier 'suivi.json'
    if (Test-Path $fSuivi) {
        $mp = [regex]::Match((Get-Content $fSuivi -Raw), '"processus_jeu"\s*:\s*"([^"]+)"')
        if ($mp.Success) { $nomProcessus = $mp.Groups[1].Value }
    }
} catch { }
$script:fgPid = 0; $script:fgOk = $false; $script:fgT = [DateTime]::MinValue
function Jeu-Au-Premier-Plan {
    $h = [Win32]::GetForegroundWindow()
    if ($h -eq [IntPtr]::Zero) { return $false }
    [uint32]$p2 = 0
    [void][Win32]::GetWindowThreadProcessId($h, [ref]$p2)
    if ($p2 -eq $PID) { return $true }
    $now = Get-Date
    if ($p2 -eq $script:fgPid -and ($now - $script:fgT).TotalSeconds -lt 2) { return $script:fgOk }
    $ok = $false
    try { $ok = ((Get-Process -Id $p2 -ErrorAction Stop).ProcessName -like ($nomProcessus + '*')) } catch { $ok = $false }
    $script:fgPid = $p2; $script:fgOk = $ok; $script:fgT = $now
    return $ok
}
$script:sansEncre = 0

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = [int]$cfg.intervalle_ms
$timer.Add_Tick({
    try { Surveiller-Pause } catch { }
    try { if (Surveiller-Recolte) { return } } catch { Write-Host ('Recolte : ' + $_) }
    if ($script:masque) { return }
    # sortie rapide : le jeu n'est plus la fenetre active (Alt+Tab), ou le nom de la fiche n'est plus a l'ecran
    # (sans attendre les lectures OCR, qui sont lentes)
    try {
        $sortie = $false
        if (-not (Jeu-Au-Premier-Plan)) {
            if ($script:visible) { $sortie = $true } else { return }
        }
        elseif ($script:visible) {
            if (Encre-Presente $cfg.zone_nom) { $script:sansEncre = 0 }
            else { $script:sansEncre = $script:sansEncre + 1; if ($script:sansEncre -ge 2) { $sortie = $true } }
        }
        if ($sortie) {
            $script:sansEncre = 0
            $script:candidat = ''; $script:nCandidat = 0; $script:dernier = ''; $script:echecs = 0
            Afficher $false
            return
        }
    } catch { }
    try {
        $script:inconnu = ''
        $script:douteux = ''
        $nom = Lire-Zone $cfg.zone_nom { param($t) Trouver-Espece $t }
        $score = $null
        $estZero = $false
        $script:vuChiffre = $false
        if ($nom) {
            $script:nomCourant = $nom
            # lecture par gabarits de chiffres (prioritaire) ; l'OCR ne sert que si elle ne conclut pas
            $score = $null
            $gab = Lire-Score-Gabarits
            if ($gab) {
                if ($gab[0] -eq 0 -and $gab[1] -eq 0) { $score = 'ZERO' }
                elseif ($gab[0] -le $gab[1] -and (Score-Plausible $script:nomCourant $gab[0] $gab[1])) { $score = @($gab[0], $gab[1]) }
            }
            # un score n'est accepte que s'il est vraisemblable pour l'espece : sinon on essaie la lecture suivante
            if (-not $score) { $score = Lire-Zone $cfg.zone_score {
                param($t)
                if ($t -match '\d') { $script:vuChiffre = $true }
                $r = Trouver-Score $t
                if ($r) {
                    if (Score-Plausible $script:nomCourant $r[0] $r[1]) { return $r }
                    $script:douteux = ('' + $r[0] + ' - ' + $r[1])
                }
                if ($t -match '^\D*0\D*$') { return 'ZERO' }
                return $null
            } $true }
            # score a un seul chiffre (OCR muet) ou petite plage ("6 - 7") : on le lit dans sa ligne, avec la distance
            if (-not $score -and (Encre-Presente $cfg.zone_score)) {
                $lig = Lire-Chiffre-Ligne $cfg.zone_score
                if ($lig) {
                    if ($lig[1] -eq 0 -and $lig[0] -eq 0) { $score = 'ZERO' }
                    elseif ($lig[0] -le $lig[1] -and (Score-Plausible $script:nomCourant $lig[0] $lig[1])) { $score = @($lig[0], $lig[1]) }
                    else { $script:douteux = ('' + $lig[0] + ' - ' + $lig[1]) }
                }
            }
            # aucun chiffre lu mais du texte clair dans la zone : c'est le "0" seul que l'OCR ne lit pas
            if (-not $score -and -not $script:douteux -and -not $script:vuChiffre -and (Encre-Presente $cfg.zone_score)) {
                $seul = Lire-Chiffre-Tiret $cfg.zone_score
                if ($null -eq $seul) { $seul = Lire-Chiffre-Seul $cfg.zone_score }
                if ($null -eq $seul -and $script:dernierKO -ne $nom) {
                    # chiffre seul illisible : on garde une capture pour comprendre (le 0 seul est pris pour un zero)
                    Write-Host ('Chiffre seul non lu pour : ' + $nom + ' (pris pour 0)')
                    $script:dernierKO = $nom
                    Enregistrer-Echec
                }
                if ($null -eq $seul -or $seul -eq 0) { $score = 'ZERO' }
                elseif (Score-Plausible $script:nomCourant $seul $seul) { $score = @($seul, $seul) }
                else { $script:douteux = ('' + $seul) }
            }
            if ($score -and $score -isnot [string]) { $score = Verifier-Chiffres $score }
            if ($score -is [string]) {
                # la fiche affiche "0" seul (femelle sans trophee) : on garde l'encadre avec 0 partout
                $score = @(0, 0)
                $estZero = $true
            }
            elseif (-not $score -and $script:dernierKO -ne $nom) {
                $detail = ''
                if ($script:douteux) { $detail = ' (derniere lecture ecartee : ' + $script:douteux + ')' }
                Write-Host ("Score non lu pour : " + $nom + $detail)
                $script:dernierKO = $nom
                Enregistrer-Echec
            }
        }
        elseif ($script:inconnu -and $script:inconnu -ne $script:dernierInconnu) {
            # une fiche est peut-etre affichee mais l'espece n'est pas dans especes.json
            $sc = Lire-Zone $cfg.zone_score { param($t) Trouver-Score $t }
            if ($sc) {
                Write-Host ("Espece non reconnue : '" + $script:inconnu + "' (score " + $sc[0] + " - " + $sc[1] + "). Ajoute-la dans especes.json.")
                $script:dernierInconnu = $script:inconnu
            }
        }

        if ($nom -and $score) {
            $script:dernierKO = ''
            $script:echecs = 0
            $cle = "$nom|$($score[0])|$($score[1])"
            if ($cle -eq $script:candidat) { $script:nCandidat = $script:nCandidat + 1 }
            else { $script:candidat = $cle; $script:nCandidat = 1 }
            # affichage immediat quand l'encadre est cache ; pour changer une valeur deja affichee,
            # la nouvelle lecture doit etre vue deux fois (evite les va-et-vient entre deux lectures)
            if ($script:nCandidat -ge 2 -or -not $script:visible) {
                $aRedessiner = $false
                if ($cle -ne $script:dernier) {
                    if ($estZero) { Write-Host ("Lu : {0}, score 0 (pas de trophee)" -f $nom) }
                    else { Write-Host ("Lu : {0}, score {1} - {2}" -f $nom, $score[0], $score[1]) }
                    $probs = Probas $score[0] $score[1] $especes[$nom]
                    if ($estZero) { foreach ($k in @($probs.Keys)) { $probs[$k] = 0.0 } }
                    $script:etat = @{
                        nom = $nom; bas = $score[0]; haut = $score[1]; zero = $estZero
                        seuils = $especes[$nom]; probs = $probs; message = (Message-Rang $probs)
                    }
                    $script:dernier = $cle
                    $aRedessiner = $true
                }
                if (-not $script:visible) { Afficher $true; $aRedessiner = $true }
                if ($aRedessiner) { Rendre-Overlay }
            }
        } else {
            $script:echecs = $script:echecs + 1
            # on garde l'encadre (et la lecture en cours de confirmation) tant que la fiche
            # n'a pas disparu pendant plusieurs lectures de suite
            if ($script:echecs -ge 4) {
                $script:candidat = ''
                $script:nCandidat = 0
                if ($script:visible) {
                    $script:dernier = ''
                    Afficher $false
                }
            }
        }

        # on garde l'encadre au premier plan, meme si le jeu repasse devant (ex. en levant les jumelles)
        if ($script:visible) {
            [void][Win32]::SetWindowPos($hwnd, [IntPtr]::new(-1), 0, 0, 0, 0, 0x53)
        }
    } catch {
        Write-Host ('Erreur : ' + $_)
    }
})

# case "Afficher la barre de potentiel" du panneau du suivi : potentiel_actif.txt contient 0 ou 1
$fichierActif = Join-Path $dossier 'potentiel_actif.txt'
$script:masque = $false
function Lire-Actif {
    $m = $false
    try { if ((Test-Path $fichierActif) -and ((Get-Content $fichierActif -Raw).Trim() -eq '0')) { $m = $true } } catch { }
    if ($m -and -not $script:masque) {
        $script:masque = $true
        $script:candidat = ''; $script:nCandidat = 0; $script:dernier = ''; $script:echecs = 0
        Afficher $false
    } elseif (-not $m -and $script:masque) {
        $script:masque = $false
    }
}
Lire-Actif
$timerActif = New-Object System.Windows.Forms.Timer
$timerActif.Interval = 500
$timerActif.Add_Tick({ Lire-Actif })
$timerActif.Start()
Write-Host 'Overlay lance. Ferme cette fenetre pour l''arreter.'
$timer.Start()
[System.Windows.Forms.Application]::Run((New-Object System.Windows.Forms.ApplicationContext))
