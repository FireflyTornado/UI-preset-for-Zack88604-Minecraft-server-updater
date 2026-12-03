[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$projectRoot = [IO.Path]::GetFullPath($PSScriptRoot)
$providedApiDir = Join-Path $projectRoot "provided-api"
$sourceDir = Join-Path $projectRoot "src"
$testDir = Join-Path $projectRoot "test"
$resourceDir = Join-Path $projectRoot "resources"
$metadataDir = Join-Path $projectRoot "metadata/META-INF"
$libraryDir = Join-Path $projectRoot "lib/javafx"
$distDir = Join-Path $projectRoot "dist"
$buildRoot = Join-Path $projectRoot "build"
$buildId = [guid]::NewGuid().ToString("N")
$buildDir = Join-Path $buildRoot $buildId
$classesDir = Join-Path $buildDir "classes"
$hostClassesDir = Join-Path $buildDir "host-classes"
$testClassesDir = Join-Path $buildDir "test-classes"
$hostApiJar = Join-Path $buildDir "host-api.jar"
$presetClassesJar = Join-Path $buildDir "preset-classes.jar"
$commonDir = Join-Path $buildDir "common"
$packagesDir = Join-Path $buildDir "packages"
$verifiedModulesDir = Join-Path $buildDir "openjfx"

$guiMetadataPath = Join-Path $metadataDir "mc-update-gui.properties"
$guiMetadataSnapshot = @(Get-Content -LiteralPath $guiMetadataPath -Encoding UTF8)
$versionLines = @($guiMetadataSnapshot | Where-Object { $_ -match '^version=' })
$versionMatch = [regex]::Match(($versionLines -join [Environment]::NewLine), '\Aversion=([A-Za-z0-9][A-Za-z0-9._-]*)\z')
if ($versionLines.Count -ne 1 -or -not $versionMatch.Success) {
    throw "Missing or invalid preset version in $guiMetadataPath"
}
$version = $versionMatch.Groups[1].Value
$javaFxVersion = "21.0.4"
$connectTimeoutSeconds = 15
$transferTimeoutSeconds = 120
$modules = @("javafx-base", "javafx-graphics", "javafx-controls")
$platforms = [ordered]@{
    win = @("windows", "x64")
    linux = @("linux", "x64")
    mac = @("macos", "x64")
    "mac-aarch64" = @("macos", "arm64")
}
# OpenJFX artefacts checked against Maven Central's detached signatures.
# Signing key fingerprint: 81CCDC71C7D61C179B27002D6A9FBE152D4C64D1 (Johan Vos).
$pinnedHashes = @{
    "21.0.4/win/javafx-base" =
            "daedb2fe921bf1c03c43f032078f01f6201d5ffa86ce353f4bac77b0d7eae346"
    "21.0.4/win/javafx-graphics" =
            "f0a0e80d0a4c75966070823d92bf9c051d34c1fa75525e9ef7687d15a918799c"
    "21.0.4/win/javafx-controls" =
            "1a958b25299bfda612475c6062b98002178124cab3cc5f76e82b6ead21cc7a6d"
    "21.0.4/linux/javafx-base" =
            "cbddc7d0127ea399c36e348a53c8361f1940a9e94c61446f075436a9947b2c68"
    "21.0.4/linux/javafx-graphics" =
            "43e6c26cb42821f68709a0c29eaa5723b609712f88e390fcbb7991ea25661967"
    "21.0.4/linux/javafx-controls" =
            "1f446fcd63cd26c9b3d5631291c9cbc14aa5240b98cf631a88ba5aa4eefa1631"
    "21.0.4/mac/javafx-base" =
            "c22dbf1dbc2b15ae891a24fb19ac5159448bbbaf592f7be8b584b8205309bec0"
    "21.0.4/mac/javafx-graphics" =
            "77c4faca3ccfe0322737c5c892ff19abef172ddba57a61e2c074db6ea5d3fab0"
    "21.0.4/mac/javafx-controls" =
            "4589696ac0e619b0741bbee886965a620de7042dd3f40311858cc31c76451a70"
    "21.0.4/mac-aarch64/javafx-base" =
            "b3a64c149b866ada621469d7f83bcbafd0731902bf445dbcf7c08d035e13a0d1"
    "21.0.4/mac-aarch64/javafx-graphics" =
            "230c75468436d4fdbcdafea03992b3595347e3681f06281c02ed5fc0fa3d629b"
    "21.0.4/mac-aarch64/javafx-controls" =
            "325f316969b8cf92e6b0f0bfc9a9ef9cf3d072f59cf0fe08228471e6d581a589"
}

function Get-Sha256([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha256.ComputeHash($stream))).
                Replace("-", "").ToLowerInvariant()
    } finally {
        $sha256.Dispose()
        $stream.Dispose()
    }
}

function Receive-OpenJfxWithHttpClient([uri]$Url, [string]$Destination) {
    # Read the headers with a separate timeout so a stalled response body has its own deadline.
    Add-Type -AssemblyName System.Net.Http
    $client = [Net.Http.HttpClient]::new()
    $client.Timeout = [TimeSpan]::FromSeconds($connectTimeoutSeconds)
    try {
        $response = $client.GetAsync($Url, [Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        try {
            $response.EnsureSuccessStatusCode() | Out-Null
            $inputStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
            try {
                $outputStream = [IO.File]::Create($Destination)
                try {
                    $transfer = $inputStream.CopyToAsync($outputStream)
                    if (-not $transfer.Wait([TimeSpan]::FromSeconds($transferTimeoutSeconds))) {
                        throw "OpenJFX download exceeded $transferTimeoutSeconds seconds: $Url"
                    }
                } finally {
                    $outputStream.Dispose()
                }
            } finally {
                $inputStream.Dispose()
            }
        } finally {
            $response.Dispose()
        }
    } finally {
        $client.Dispose()
    }
}

function Receive-OpenJfxFile([uri]$Url, [string]$Destination) {
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($null -eq $curl) {
        Receive-OpenJfxWithHttpClient $Url $Destination
        return
    }
    $options = @('--fail', '--location', '--connect-timeout', $connectTimeoutSeconds,
            '--max-time', $transferTimeoutSeconds, '--retry', '3', '--retry-delay', '2',
            '--output', $Destination, $Url.AbsoluteUri)
    & $curl.Source @options
    if ($LASTEXITCODE -ne 0) {
        throw "curl failed to download $Url (exit code $LASTEXITCODE)"
    }
}

function Get-OpenJfxRuntime([string]$Classifier) {
    $runtime = @{}
    foreach ($module in $modules) {
        $fileName = "$module-$javaFxVersion-$Classifier.jar"
        $pinKey = "$javaFxVersion/$Classifier/$module"
        if (-not $pinnedHashes.ContainsKey($pinKey)) {
            throw "Missing pinned OpenJFX SHA-256 for $pinKey"
        }
        $expected = $pinnedHashes[$pinKey]
        $cached = Join-Path $libraryDir $fileName
        $snapshot = Join-Path $verifiedModulesDir $fileName
        $cacheHit = Test-Path -LiteralPath $cached -PathType Leaf
        if ($cacheHit) {
            Copy-Item -LiteralPath $cached -Destination $snapshot
        } else {
            $url = "https://repo.maven.apache.org/maven2/org/openjfx/$module/$javaFxVersion/$fileName"
            Write-Host "[deps] Downloading $fileName from Maven Central"
            Receive-OpenJfxFile $url $snapshot
        }
        if ((Get-Sha256 $snapshot) -cne $expected) {
            throw "OpenJFX SHA-256 mismatch for $fileName"
        }
        Write-Host "[deps] Verified $fileName"
        if (-not $cacheHit) {
            $temporary = "$cached.download-$buildId"
            try {
                Copy-Item -LiteralPath $snapshot -Destination $temporary
                Move-Item -LiteralPath $temporary -Destination $cached -Force
            } finally {
                if (Test-Path -LiteralPath $temporary) {
                    Remove-Item -LiteralPath $temporary -Force
                }
            }
        }
        $runtime[$module] = @{ Path = $snapshot; Sha256 = $expected; FileName = $fileName }
    }
    return $runtime
}

function Test-PresetArchive([string]$Artifact, [string[]]$RuntimeEntries) {
    $entries = @(& jar tf $Artifact)
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to list preset archive: $Artifact"
    }
    $requiredEntries = @(
        "META-INF/mc-update-gui.properties",
        "META-INF/mc-update-runtime.properties",
        "META-INF/LICENSE",
        "META-INF/NOTICE",
        "META-INF/THIRD_PARTY_NOTICES.md",
        "META-INF/licenses/openjfx/LICENSE",
        "META-INF/licenses/openjfx/ADDITIONAL_LICENSE_INFO",
        "META-INF/licenses/openjfx/ASSEMBLY_EXCEPTION",
        "com/fireflytornado/mcupdate/javafx/JavaFxPresetFactory.class",
        "com/fireflytornado/mcupdate/javafx/JavaFxPresetEntrypoint.class",
        "ui.css",
        "lang/messages.properties",
        "lang/messages_zh_CN.properties",
        "lang/messages_zh_TW.properties",
        "images/preparing.png"
    ) + $RuntimeEntries
    foreach ($entry in $requiredEntries) {
        if ($entries -notcontains $entry) {
            throw "Packaged preset is missing required entry: $entry"
        }
    }
    if ($entries | Where-Object { $_ -like "com/zack88604/autoupdater/gui/api/*" }) {
        throw "Preset must not bundle updater API classes"
    }
    $embeddedRuntime = @($entries | Where-Object { $_ -like "runtime/*.jar" })
    if ($embeddedRuntime.Count -ne $RuntimeEntries.Count) {
        throw "Preset has unexpected runtime entries: $Artifact"
    }
}

function Clear-RetiredPresetArchives([string]$ReleaseRoot, [string]$CurrentRelease) {
    # These flat archives came from builds that predate the release index.
    foreach ($archive in (Get-ChildItem -LiteralPath $distDir -File -Filter 'fireflytornado-javafx-preset-*.jar')) {
        try { Remove-Item -LiteralPath $archive.FullName -Force } catch { Write-Warning $_ }
    }
    foreach ($release in (Get-ChildItem -LiteralPath $ReleaseRoot -Directory)) {
        if ($release.Name -eq $CurrentRelease -or $release.Name -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*-[0-9a-f]{32}$') {
            continue
        }
        try {
            $path = (Resolve-Path -LiteralPath $release.FullName).Path
            if ((Split-Path -Parent $path) -ne $ReleaseRoot -or ($release.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "Unexpected release path: $path"
            }
            Remove-Item -LiteralPath $path -Recurse -Force
        } catch {
            Write-Warning "Unable to remove retired preset release $($release.Name): $_"
        }
    }
}

function Publish-PresetRelease {
    $name = "$version-$buildId"
    $artifacts = @(Get-ChildItem -LiteralPath $packagesDir -Filter '*.jar' -File | Sort-Object Name | ForEach-Object {
        [ordered]@{ file = $_.Name; sha256 = Get-Sha256 $_.FullName }
    })
    if ($artifacts.Count -ne ($platforms.Count + 1)) {
        throw "Cannot publish an incomplete set of preset archives"
    }
    $manifest = [ordered]@{ version = $version; directory = "releases/$name"; artifacts = $artifacts }

    $releases = Join-Path $distDir 'releases'
    New-Item -ItemType Directory -Force -Path $distDir, $releases | Out-Null
    foreach ($directory in @($distDir, $releases)) {
        if ((Get-Item -LiteralPath $directory).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected linked release directory: $directory"
        }
    }
    $releaseRoot = (Resolve-Path -LiteralPath $releases).Path
    $releasePath = [IO.Path]::GetFullPath((Join-Path $releaseRoot $name))
    $stagedPackages = (Resolve-Path -LiteralPath $packagesDir).Path
    if ((Split-Path -Parent $stagedPackages) -ne $buildDir -or (Split-Path -Parent $releasePath) -ne $releaseRoot) {
        throw 'Unexpected preset staging or publication path'
    }

    $current = Join-Path $distDir 'current.json'
    $next = Join-Path $distDir ".current-$buildId.tmp"
    $backup = Join-Path $distDir ".current-$buildId.old"
    $lock = [IO.File]::Open((Join-Path $distDir '.publish.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    try {
        [IO.File]::WriteAllText($next, ($manifest | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
        [IO.Directory]::Move($stagedPackages, $releasePath)
        # The index is the commit point. The old release stays in place until the new set is active.
        if ([IO.File]::Exists($current)) {
            [IO.File]::Replace($next, $current, $backup)
        } else {
            [IO.File]::Move($next, $current)
        }
        Clear-RetiredPresetArchives $releaseRoot $name
    } finally {
        foreach ($temporary in @($next, $backup)) {
            Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
        }
        $lock.Dispose()
    }
    foreach ($artifact in $artifacts) {
        Write-Host "[done] $(Join-Path $releasePath $artifact.file)"
        Write-Host "[sha256] $($artifact.sha256)"
    }
    Write-Host "[release] $current"
}

New-Item -ItemType Directory -Force -Path $classesDir, $hostClassesDir, $testClassesDir,
        (Join-Path $commonDir "META-INF/licenses"), $packagesDir, $verifiedModulesDir, $libraryDir | Out-Null

try {
    $windowsRuntime = Get-OpenJfxRuntime "win"

    $providedApiFiles = @(Get-ChildItem -LiteralPath $providedApiDir -Recurse -Filter "*.java" |
            ForEach-Object { $_.FullName })
    if ($providedApiFiles.Count -eq 0) {
        throw "No provided updater API sources found in $providedApiDir"
    }
    Write-Host "[api] Compiling the repository-local updater API contract"
    & javac --release 17 -encoding UTF-8 -d $hostClassesDir @providedApiFiles
    if ($LASTEXITCODE -ne 0) {
        throw "Provided updater API compilation failed"
    }
    & jar cf $hostApiJar -C $hostClassesDir .
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to package the temporary updater API classpath"
    }

    $sourceFiles = @(Get-ChildItem -LiteralPath $sourceDir -Recurse -Filter "*.java" |
            ForEach-Object { $_.FullName })
    if ($sourceFiles.Count -eq 0) {
        throw "No preset Java sources found"
    }
    # Compile once against the selected OpenJFX API. Only the embedded runtime varies by platform.
    $compileClasspath = (@($hostApiJar) + @($modules | ForEach-Object { $windowsRuntime[$_].Path })) -join [IO.Path]::PathSeparator
    Write-Host "[build] Compiling preset sources"
    & javac --release 17 -encoding UTF-8 -cp $compileClasspath -d $classesDir @sourceFiles
    if ($LASTEXITCODE -ne 0) {
        throw "Preset compilation failed"
    }
    & jar cf $presetClassesJar -C $classesDir .
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to package the temporary preset test classpath"
    }

    $testClasspath = "$hostApiJar$([IO.Path]::PathSeparator)$presetClassesJar"
    $bootstrapSmokeTest = Join-Path $testDir "com/fireflytornado/mcupdate/javafx/PresetBootstrapSmokeTest.java"
    if (Test-Path -LiteralPath $bootstrapSmokeTest -PathType Leaf) {
        & javac --release 17 -encoding UTF-8 -cp $testClasspath -d $testClassesDir $bootstrapSmokeTest
        if ($LASTEXITCODE -ne 0) {
            throw "Preset smoke-test compilation failed"
        }
        $testProcessClasspath = "$testClasspath$([IO.Path]::PathSeparator)$testClassesDir"
        & java -cp $testProcessClasspath com.fireflytornado.mcupdate.javafx.PresetBootstrapSmokeTest
        if ($LASTEXITCODE -ne 0) {
            throw "Preset bootstrap smoke test failed"
        }
    }
    $factoryBytecode = (& javap -classpath $testClasspath -verbose com.fireflytornado.mcupdate.javafx.JavaFxPresetFactory) -join [Environment]::NewLine
    if ($LASTEXITCODE -ne 0 -or $factoryBytecode -match "javafx/(application|animation|beans|collections|css|event|fxml|geometry|scene|stage|util|embed|print|concurrent)/") {
        throw "Unable to verify JavaFX isolation of the preset factory"
    }

    $baseLanguageKeys = @()
    foreach ($languageFile in @("messages.properties", "messages_zh_CN.properties", "messages_zh_TW.properties")) {
        $languagePath = Join-Path $resourceDir "lang/$languageFile"
        # PowerShell 5.1 otherwise reads BOM-less property files in the active ANSI code page.
        $languageKeys = @(Get-Content -LiteralPath $languagePath -Encoding UTF8 |
                Where-Object { $_ -match '^[^#!\s][^=]*=' } |
                ForEach-Object { ($_ -split '=', 2)[0] } |
                Sort-Object)
        if ($baseLanguageKeys.Count -eq 0) {
            $baseLanguageKeys = $languageKeys
        } elseif (Compare-Object $baseLanguageKeys $languageKeys) {
            throw "Language bundle keys do not match: $languageFile"
        }
    }

    Copy-Item -Path (Join-Path $classesDir "*") -Destination $commonDir -Recurse
    foreach ($resource in @("ui.css", "images", "lang")) {
        Copy-Item -LiteralPath (Join-Path $resourceDir $resource) -Destination $commonDir -Recurse
    }
    foreach ($notice in @("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md")) {
        Copy-Item -LiteralPath (Join-Path $projectRoot $notice) -Destination (Join-Path $commonDir "META-INF")
    }
    Copy-Item -LiteralPath (Join-Path $projectRoot "licenses/openjfx") -Destination (Join-Path $commonDir "META-INF/licenses") -Recurse

    $baseGuiMetadata = @($guiMetadataSnapshot | Where-Object { $_ -notmatch '^target-(os|arch)=' })
    $runtimeTemplate = Get-Content -Raw -LiteralPath (Join-Path $metadataDir "mc-update-runtime.properties.template")

    foreach ($variant in (@($platforms.Keys) + "shared-runtime")) {
        $stageDir = Join-Path $buildDir $variant
        Copy-Item -LiteralPath $commonDir -Destination $stageDir -Recurse
        $guiMetadata = $baseGuiMetadata
        $runtimeEntries = @()
        if ($platforms.Contains($variant)) {
            $platform = $platforms[$variant]
            $guiMetadata += @("target-os=$($platform[0])", "target-arch=$($platform[1])")
            $runtime = if ($variant -eq "win") { $windowsRuntime } else { Get-OpenJfxRuntime $variant }
            $runtimeDir = Join-Path $stageDir "runtime"
            New-Item -ItemType Directory -Path $runtimeDir | Out-Null
            $runtimeManifest = $runtimeTemplate.Replace("@JAVAFX_VERSION@", $javaFxVersion).
                    Replace("@JAVAFX_CLASSIFIER@", $variant)
            foreach ($module in $modules) {
                $dependency = $runtime[$module]
                Copy-Item -LiteralPath $dependency.Path -Destination $runtimeDir
                $runtimeEntries += "runtime/$($dependency.FileName)"
                $token = "@" + $module.ToUpperInvariant().Replace("-", "_") + "_SHA256@"
                $runtimeManifest = $runtimeManifest.Replace($token, $dependency.Sha256)
            }
        } else {
            $runtimeManifest = Get-Content -Raw -LiteralPath (Join-Path $metadataDir "mc-update-shared-runtime.properties")
        }
        Set-Content -LiteralPath (Join-Path $stageDir "META-INF/mc-update-gui.properties") -Value $guiMetadata -Encoding ascii
        Set-Content -LiteralPath (Join-Path $stageDir "META-INF/mc-update-runtime.properties") -Value $runtimeManifest -Encoding ascii -NoNewline

        $artifact = Join-Path $packagesDir "fireflytornado-javafx-preset-$version-$variant.jar"
        Write-Host "[build] Packaging $variant"
        & jar cf $artifact -C $stageDir .
        if ($LASTEXITCODE -ne 0) {
            throw "Preset packaging failed for $variant"
        }
        Test-PresetArchive $artifact $runtimeEntries
    }

    Publish-PresetRelease
} finally {
    if (Test-Path -LiteralPath $buildDir) {
        $resolvedBuild = (Resolve-Path -LiteralPath $buildDir).Path
        if (-not $resolvedBuild.StartsWith($buildRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Refusing to clean a path outside the preset build directory: $resolvedBuild"
        }
        Remove-Item -LiteralPath $resolvedBuild -Recurse -Force
    }
}
