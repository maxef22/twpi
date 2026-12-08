# Build the TWPI add-on for WebCTRL.
#
#   .\build.ps1
#   .\build.ps1 -Tomcat "D:\WebCTRL\tomcat" -Jdk "C:\Program Files\Java\jdk-11"
#   .\build.ps1 -Sign -Keystore "D:\certs\addoncert.keystore" -Storepass "***"
#
# Output: dist\twpi.addon -- the file to install into WebCTRL.
# NetBeans/Ant are not required: plain javac + zip.
#
# WebCTRL keeps an add-on in the list only if it is signed with the certificate
# installed on the server (META-INF/ADDON.SF + ADDON.RSA). Without -Sign the
# archive is valid but unsigned: it may install and then disappear after restart.
#
# Keep this file ASCII-only: Windows PowerShell 5.1 reads UTF-8 without BOM as ANSI
# and fails to parse non-Latin text.

param(
    [string]$Tomcat = "C:\Program Files\Apache Software Foundation\Tomcat 9.0",
    [string]$Jdk = "",
    [string]$OutFile = "",
    [string]$Release = "8",
    [switch]$Sign,
    [string]$Keystore = "",
    [string]$Storepass = "",
    [string]$Alias = "AddOnKeyAlias",
    [string]$Sigfile = "ADDON"
)

$ErrorActionPreference = "Stop"

$root = $PSScriptRoot
if (-not $OutFile) { $OutFile = Join-Path $root "dist\twpi.addon" }

$apiJar = Join-Path (Split-Path $root -Parent) "directaccess-api-addon-1.7.0.jar"
$jsonJar = Join-Path (Split-Path $root -Parent) "json-20251224.jar"
$servletJar = Join-Path $Tomcat "lib\servlet-api.jar"

foreach ($jar in @($apiJar, $jsonJar, $servletJar)) {
    if (-not (Test-Path -LiteralPath $jar)) {
        throw "Jar not found: $jar. Pass -Tomcat or put the jars next to the project."
    }
}

if ($Jdk) {
    $javac = Join-Path $Jdk "bin\javac.exe"
} else {
    $javac = (Get-Command javac -ErrorAction SilentlyContinue).Source
}
if (-not $javac -or -not (Test-Path -LiteralPath $javac)) {
    throw "javac not found. Pass -Jdk or add a JDK to PATH."
}

$buildDir = Join-Path $root "build"
$classesDir = Join-Path $buildDir "classes"
$stageDir = Join-Path $buildDir "stage"

Write-Host "== Clean" -ForegroundColor Cyan
foreach ($dir in @($classesDir, $stageDir)) {
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
}
New-Item -ItemType Directory -Force -Path $classesDir, $stageDir | Out-Null

$classpath = "$apiJar;$jsonJar;$servletJar"
$sources = @(Get-ChildItem -Path (Join-Path $root "src\java") -Recurse -Filter "*.java" |
    ForEach-Object { $_.FullName })

$versionText = (& $javac -version 2>&1 | Out-String).Trim()
Write-Host ("== Compiling {0} files ({1})" -f $sources.Count, $versionText) -ForegroundColor Cyan

$javacArgs = @("-encoding", "UTF-8", "-g", "-Xlint:-options", "-nowarn",
    "-d", $classesDir, "-classpath", $classpath)
if ($versionText -match 'javac 1\.8|javac 8') {
    if ($Release -ne "8") {
        Write-Host "== WARNING: this is JDK 8, cannot target $Release; building for 8" -ForegroundColor Yellow
    }
    $javacArgs += @("-source", "8", "-target", "8")
} else {
    $javacArgs += @("--release", $Release)
}

# 2>&1 is required: in Windows PowerShell 5.1 javac's stderr becomes a terminating
# error when $ErrorActionPreference is Stop.
$ErrorActionPreference = "Continue"
& $javac @javacArgs @sources 2>&1 | ForEach-Object { Write-Host $_ }
$javacExit = $LASTEXITCODE
$ErrorActionPreference = "Stop"
if ($javacExit -ne 0) { throw "javac failed (exit code $javacExit)" }

Write-Host "== Packaging" -ForegroundColor Cyan
$webappDir = Join-Path $stageDir "webapp"
$webinfDir = Join-Path $webappDir "WEB-INF"
New-Item -ItemType Directory -Force -Path (Join-Path $webinfDir "classes"), (Join-Path $webinfDir "lib") | Out-Null

Copy-Item -LiteralPath (Join-Path $root "web\info.xml") -Destination (Join-Path $stageDir "info.xml")
Copy-Item -LiteralPath (Join-Path $root "web\META-INF") -Destination $stageDir -Recurse
# index.html + status.jsp и любые другие страницы из web/
Get-ChildItem -Path (Join-Path $root "web") -File |
    Where-Object { $_.Extension -eq ".html" -or $_.Extension -eq ".jsp" -or $_.Extension -eq ".css" -or $_.Extension -eq ".js" } |
    ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $webappDir }

# WebCTRL serves add-on files through its own resource layer, which sets no
# charset -- the embedded browser then decodes UTF-8 as the system codepage and
# Cyrillic turns into mojibake. Make index.html pure ASCII: text as &#NNNN;
# entities, JS strings as \uNNNN escapes. Then the encoding does not matter.
function Convert-ToAsciiHtml([string]$text) {
    $builder = New-Object System.Text.StringBuilder ($text.Length + 4096)
    $inScript = $false
    $i = 0
    while ($i -lt $text.Length) {
        if (-not $inScript -and $i + 7 -le $text.Length -and $text.Substring($i, 7) -eq "<script") {
            $inScript = $true
            [void]$builder.Append("<script")
            $i += 7
            continue
        }
        if ($inScript -and $i + 9 -le $text.Length -and $text.Substring($i, 9) -eq "</script>") {
            $inScript = $false
            [void]$builder.Append("</script>")
            $i += 9
            continue
        }
        $ch = $text[$i]
        $code = [int]$ch
        if ($code -lt 128) {
            [void]$builder.Append($ch)
        } elseif ($inScript) {
            [void]$builder.Append(('\u{0:X4}' -f $code))
        } else {
            [void]$builder.Append(('&#{0};' -f $code))
        }
        $i++
    }
    return $builder.ToString()
}

$indexPath = Join-Path $webappDir "index.html"
$indexText = [System.IO.File]::ReadAllText($indexPath, [System.Text.Encoding]::UTF8)
$asciiText = Convert-ToAsciiHtml $indexText
[System.IO.File]::WriteAllText($indexPath, $asciiText, [System.Text.Encoding]::ASCII)

# Экраны конкретного помещения без параметров: /twpi/dash3.jsp и /twpi/tile3.jsp.
# Обычные JSP-файлы, поэтому работают даже там, где фильтры из web.xml
# не подхватываются (WebCTRL читает их при старте контекста).
$maxRooms = 40
$utf8 = New-Object System.Text.UTF8Encoding($false)
for ($n = 1; $n -le $maxRooms; $n++) {
    # JSP: forward с запасным redirect; параметр days пробрасывается дальше
    $page = '<%@ page contentType="text/html; charset=UTF-8" pageEncoding="UTF-8" %><%'
    $page += ' String days = request.getParameter("days");'
    $page += ' if (days != null && !days.matches("\\d{1,3}")) { days = null; }'
    $page += ' String target = "/room.jsp?i=' + ($n - 1) + '&embed=1" + (days == null ? "" : "&days=" + days);'
    $page += ' try { request.getRequestDispatcher(target).forward(request, response); }'
    $page += ' catch (Throwable t) { if (!response.isCommitted()) { response.sendRedirect(request.getContextPath() + target); } }'
    $page += ' %>'
    [System.IO.File]::WriteAllText((Join-Path $webappDir "dash$n.jsp"), $page, $utf8)

    $page = '<%@ page contentType="text/html; charset=UTF-8" pageEncoding="UTF-8" %><%'
    $page += ' String days = request.getParameter("days");'
    $page += ' if (days != null && !days.matches("\\d{1,3}")) { days = null; }'
    $page += ' String target = "/tile.jsp?n=' + $n + '" + (days == null ? "" : "&days=" + days);'
    $page += ' try { request.getRequestDispatcher(target).forward(request, response); }'
    $page += ' catch (Throwable t) { if (!response.isCommitted()) { response.sendRedirect(request.getContextPath() + target); } }'
    $page += ' %>'
    [System.IO.File]::WriteAllText((Join-Path $webappDir "tile$n.jsp"), $page, $utf8)

    # Период ищем в своём адресе, в адресе родительского кадра WebCTRL и в referrer:
    # WebCTRL передаёт его во внешнем кадре как ...%26days%3D400
    $daysJs = '(function(){var d=null,m;m=/[?&]days=(\d{1,3})/.exec(location.search||"");'
    $daysJs += 'if(m)d=m[1];'
    $daysJs += 'if(!d){try{if(parent&&parent!==window){var p=parent.location.href||"";'
    $daysJs += 'm=/[?&]days=(\d{1,3})/.exec(p)||/days(?:%3D|=)(\d{1,3})/i.exec(p);if(m)d=m[1];}}catch(e){}}'
    $daysJs += 'if(!d){m=/days(?:%3D|=)(\d{1,3})/i.exec(document.referrer||"");if(m)d=m[1];}'
    $daysJs += 'return d;})()'

    # Статический HTML: переадресация скриптом, чтобы сохранить ?days=
    $base = 'room.jsp?i=' + ($n - 1) + '&embed=1'
    $html = '<!doctype html><html><head><meta charset="utf-8">'
    $html += '<noscript><meta http-equiv="refresh" content="0;url=' + $base + '"></noscript>'
    $html += '<script>var d=' + $daysJs + ';'
    $html += 'location.replace("' + $base + '"+(d?"&days="+d:""));</script>'
    $html += '</head><body></body></html>'
    [System.IO.File]::WriteAllText((Join-Path $webappDir "dash$n.html"), $html, $utf8)

    $base = 'tile.jsp?n=' + $n
    $html = '<!doctype html><html><head><meta charset="utf-8">'
    $html += '<noscript><meta http-equiv="refresh" content="0;url=' + $base + '"></noscript>'
    $html += '<script>var d=' + $daysJs + ';'
    $html += 'location.replace("' + $base + '"+(d?"&days="+d:""));</script>'
    $html += '</head><body></body></html>'
    [System.IO.File]::WriteAllText((Join-Path $webappDir "tile$n.html"), $html, $utf8)
}

Copy-Item -LiteralPath (Join-Path $root "web\WEB-INF\web.xml") -Destination $webinfDir
Copy-Item -Path (Join-Path $classesDir "*") -Destination (Join-Path $webinfDir "classes") -Recurse
Copy-Item -LiteralPath $jsonJar -Destination (Join-Path $webinfDir "lib")

# MANIFEST.MF inside META-INF, like the other add-ons
Copy-Item -LiteralPath (Join-Path $root "src\conf\MANIFEST.MF") -Destination (Join-Path $stageDir "META-INF\MANIFEST.MF")

$outDir = Split-Path $OutFile -Parent
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if (Test-Path -LiteralPath $OutFile) { Remove-Item -LiteralPath $OutFile -Force }

try { Add-Type -AssemblyName System.IO.Compression } catch { }
try { Add-Type -AssemblyName System.IO.Compression.FileSystem } catch { }

$zip = [System.IO.Compression.ZipFile]::Open($OutFile, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    # WebCTRL recognizes a web add-on by an explicit "webapp/" entry:
    # ExtensionManager.supportsType() does zip.getEntry("webapp/") and skips the
    # archive entirely when the directory entry is missing. Files alone are not
    # enough -- such an add-on installs manually but disappears on restart.
    Get-ChildItem -Path $stageDir -Recurse -Directory | Sort-Object FullName | ForEach-Object {
        $dirName = $_.FullName.Substring($stageDir.Length + 1).Replace("\", "/") + "/"
        $zip.CreateEntry($dirName) | Out-Null
    }
    Get-ChildItem -Path $stageDir -Recurse -File | ForEach-Object {
        $name = $_.FullName.Substring($stageDir.Length + 1).Replace("\", "/")
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $name) | Out-Null
    }
} finally {
    $zip.Dispose()
}

if ($Sign) {
    if (-not $Keystore -or -not (Test-Path -LiteralPath $Keystore)) {
        throw "Sign: keystore not found. Pass -Keystore <path to addoncert.keystore>."
    }
    if (-not $Storepass) { $Storepass = $env:ADDON_KEYSTORE_PASS }

    # javac on PATH may be a shim (Oracle javapath) without jarsigner next to it.
    $jarsigner = $null
    $candidates = @()
    if ($javac) { $candidates += (Join-Path (Split-Path $javac) "jarsigner.exe") }
    if ($env:JAVA_HOME) { $candidates += (Join-Path $env:JAVA_HOME "bin\jarsigner.exe") }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { $jarsigner = $candidate; break }
    }
    if (-not $jarsigner) {
        $found = Get-ChildItem -Path (Join-Path $env:ProgramFiles "Java") -Filter "jarsigner.exe" `
            -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { $jarsigner = $found.FullName }
    }
    if (-not $jarsigner) {
        throw "Sign: jarsigner.exe not found. Pass -Jdk <JDK folder>."
    }

    Write-Host ("== Signing ({0})" -f $jarsigner) -ForegroundColor Cyan
    $signArgs = @("-keystore", $Keystore, "-sigfile", $Sigfile)
    if ($Storepass) { $signArgs += @("-storepass", $Storepass) }
    $signArgs += @($OutFile, $Alias)

    $ErrorActionPreference = "Continue"
    & $jarsigner @signArgs 2>&1 | ForEach-Object { Write-Host $_ }
    $signExit = $LASTEXITCODE
    $ErrorActionPreference = "Stop"
    if ($signExit -ne 0) { throw "jarsigner failed (exit code $signExit)" }
}

$size = (Get-Item -LiteralPath $OutFile).Length
Write-Host ("== Done: {0} ({1:N0} bytes)" -f $OutFile, $size) -ForegroundColor Green
