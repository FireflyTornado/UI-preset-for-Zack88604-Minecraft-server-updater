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

$guiMetadataPath = Join-Path $metadataDir "mc-update-gui.properties"
$versionMatch = [regex]::Match((Get-Content -Raw -LiteralPath $guiMetadataPath),
        '(?m)^version=([A-Za-z0-9][A-Za-z0-9._-]*)\r?$')
if (-not $versionMatch.Success) {
    throw "Missing or invalid preset version in $guiMetadataPath"
}
$version = $versionMatch.Groups[1].Value
$javaFxVersion = "21.0.4"
$modules = @("javafx-base", "javafx-graphics", "javafx-controls")
$platforms = [ordered]@{
    win = @("windows", "x64")
    linux = @("linux", "x64")
    mac = @("macos", "x64")
    "mac-aarch64" = @("macos", "arm64")
}
$pinnedHashes = @{
    "21.0.4/win/javafx-base" =
            "daedb2fe921bf1c03c43f032078f01f6201d5ffa86ce353f4bac77b0d7eae346"
    "21.0.4/win/javafx-graphics" =
            "f0a0e80d0a4c75966070823d92bf9c051d34c1fa75525e9ef7687d15a918799c"
    "21.0.4/win/javafx-controls" =
            "1a958b25299bfda612475c6062b98002178124cab3cc5f76e82b6ead21cc7a6d"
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

function Get-OpenJfxRuntime([string]$Classifier) {
    $runtime = @{}
    foreach ($module in $modules) {
        $fileName = "$module-$javaFxVersion-$Classifier.jar"
        $target = Join-Path $libraryDir $fileName
        $pinKey = "$javaFxVersion/$Classifier/$module"
        $temporary = $null
        try {
            $source = $target
            if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
                $url = "https://repo.maven.apache.org/maven2/org/openjfx/$module/$javaFxVersion/$fileName"
                $temporary = "$target.download-$buildId"
                $source = $temporary
                Write-Host "[deps] Downloading $fileName from Maven Central"
                $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
                if ($null -ne $curl) {
                    & $curl.Source --fail --location --retry 3 --retry-delay 2 --output $temporary $url
                    if ($LASTEXITCODE -ne 0) {
                        throw "curl failed to download $fileName"
                    }
                } else {
                    Invoke-WebRequest -Uri $url -OutFile $temporary
                }
            }
            $hash = Get-Sha256 $source
            if ($pinnedHashes.ContainsKey($pinKey)) {
                if ($hash -ne $pinnedHashes[$pinKey]) {
                    throw "SHA-256 mismatch for $fileName"
                }
                Write-Host "[deps] Verified $fileName"
            } else {
                Write-Warning "No pinned SHA-256 is configured for $fileName"
            }
            if ($null -ne $temporary) {
                Move-Item -LiteralPath $temporary -Destination $target -Force
            }
            $runtime[$module] = @{ Path = $target; Sha256 = $hash; FileName = $fileName }
        } finally {
            if ($null -ne $temporary -and (Test-Path -LiteralPath $temporary)) {
                Remove-Item -LiteralPath $temporary -Force
            }
        }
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

New-Item -ItemType Directory -Force -Path $classesDir, $hostClassesDir, $testClassesDir,
        (Join-Path $commonDir "META-INF/licenses"), $packagesDir, $libraryDir, $distDir | Out-Null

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

    $baseGuiMetadata = @(Get-Content -LiteralPath $guiMetadataPath | Where-Object { $_ -notmatch '^target-(os|arch)=' })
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

    # Publish only after all variants have passed archive verification.
    foreach ($package in (Get-ChildItem -LiteralPath $packagesDir -Filter "*.jar")) {
        $artifact = Join-Path $distDir $package.Name
        Move-Item -LiteralPath $package.FullName -Destination $artifact -Force
        Write-Host "[done] $artifact"
        Write-Host "[sha256] $(Get-Sha256 $artifact)"
    }
} finally {
    if (Test-Path -LiteralPath $buildDir) {
        $resolvedBuild = (Resolve-Path -LiteralPath $buildDir).Path
        if (-not $resolvedBuild.StartsWith($buildRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Refusing to clean a path outside the preset build directory: $resolvedBuild"
        }
        Remove-Item -LiteralPath $resolvedBuild -Recurse -Force
    }
}
