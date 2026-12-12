param(
    [string]$DumpFile = (Join-Path $PSScriptRoot '..\backend\mandi_predict_ti_import.sql'),
    [string]$DatabaseName = 'mandi_predict_cloud',
    [switch]$VerifyExisting
)

$ErrorActionPreference = 'Stop'
$mysqlExe = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe'
$databaseName = $DatabaseName
$passwordPointer = [IntPtr]::Zero
$configPath = $null

function Escape-MySqlOption([string]$Value) {
    return $Value.Replace('\', '\\').Replace('"', '\"')
}

function Invoke-TiDbQuery([string[]]$QueryArguments) {
    $output = & $mysqlExe "--defaults-extra-file=$configPath" --default-character-set=utf8mb4 --batch --skip-column-names @QueryArguments
    if ($LASTEXITCODE -ne 0) {
        throw 'TiDB connection/query failed. Check the endpoint, username, CA file, allowed IP, and password.'
    }
    return ($output -join "`n").Trim()
}

function Get-DumpRowCounts([string]$Path) {
    $counts = [ordered]@{}
    # mysqldump uses one INSERT statement per line and quotes escaped field values.
    $tokens = [regex]::new("'(?:[^'\\]|\\.|'')*'|[()]", [Text.RegularExpressions.RegexOptions]::Compiled)
    $reader = [IO.File]::OpenText((Resolve-Path -LiteralPath $Path).Path)
    try {
        while ($null -ne ($line = $reader.ReadLine())) {
            if ($line -match '^CREATE TABLE \x60([A-Za-z0-9_]+)\x60') {
                $counts[$Matches[1]] = [long]0
            }
            elseif ($line -match '^INSERT INTO \x60([A-Za-z0-9_]+)\x60 VALUES (?=\()' -and $line.EndsWith(');')) {
                $name = $Matches[1]
                if (-not $counts.Contains($name)) { throw 'INSERT has no matching CREATE TABLE in the export.' }
                $depth = 0
                foreach ($token in $tokens.Matches($line)) {
                    if ($token.Length -ne 1) { continue }
                    if ($token.Value -eq '(') {
                        if ($depth -eq 0) { $counts[$name]++ }
                        $depth++
                    }
                    else { $depth-- }
                }
                if ($depth -ne 0) { throw 'An INSERT in the export could not be counted.' }
            }
            elseif ($line -match '^\s*(?:INSERT|REPLACE)\b') {
                throw 'Unsupported data statement format in the export.'
            }
        }
    }
    finally { $reader.Dispose() }
    if ($counts.Count -eq 0) { throw 'No tables were found in the export.' }
    return ,$counts
}

function Confirm-TiDbRowCounts($ExpectedCounts) {
    $tableCount = Invoke-TiDbQuery @("--execute=SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='$databaseName' AND table_type='BASE TABLE'")
    if ([int]$tableCount -ne $ExpectedCounts.Count) {
        throw "Database '$databaseName' has $tableCount tables. The export contains $($ExpectedCounts.Count)."
    }
    $quote = [char]96
    foreach ($entry in $ExpectedCounts.GetEnumerator()) {
        $actual = Invoke-TiDbQuery @("--database=$databaseName", "--execute=SELECT COUNT(*) FROM $quote$($entry.Key)$quote")
        if ([long]$actual -ne $entry.Value) {
            throw "Table '$($entry.Key)' has $actual rows. The export contains $($entry.Value)."
        }
        Write-Output "Verified $($entry.Key): $actual rows."
    }
}

function Get-TableAtSqlLine([string]$Path, [int]$TargetLine) {
    if ($TargetLine -lt 1) { return $null }
    $reader = [IO.File]::OpenText((Resolve-Path -LiteralPath $Path).Path)
    $tableName = $null
    try {
        for ($lineNumber = 1; $lineNumber -le $TargetLine; $lineNumber++) {
            $line = $reader.ReadLine()
            if ($null -eq $line) { break }
            if ($line -match '^\s*(?:CREATE TABLE|INSERT INTO)\s+`(?<name>[^`]+)`') {
                $tableName = $matches['name']
            }
        }
    }
    finally { $reader.Dispose() }
    return $tableName
}

if (-not (Test-Path -LiteralPath $DumpFile -PathType Leaf)) {
    throw "Migration export was not found: $DumpFile"
}
if (-not (Test-Path -LiteralPath $mysqlExe -PathType Leaf)) {
    throw 'MySQL CLI was not found at the installed MySQL Server path.'
}
if ($databaseName -notmatch '^[A-Za-z0-9_]+$') {
    throw 'Database name may contain only ASCII letters, digits, and underscores.'
}

$hostName = (Read-Host 'TiDB host (from the Connect dialog)').Trim()
$userName = (Read-Host 'TiDB username (from the Connect dialog)').Trim()
$caFile = (Read-Host 'Full path to the downloaded TiDB CA certificate').Trim()
if (-not (Test-Path -LiteralPath $caFile -PathType Leaf)) {
    throw 'The CA certificate file was not found.'
}
$securePassword = Read-Host 'TiDB password (input is hidden)' -AsSecureString
$passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
$plainPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)

$tempName = [IO.Path]::GetRandomFileName()
$configPath = Join-Path $env:TEMP ($tempName + '.cnf')
$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$caFile = $caFile.Replace('\', '/')
$configText = @"
[client]
host="$(Escape-MySqlOption $hostName)"
port=4000
user="$(Escape-MySqlOption $userName)"
password="$(Escape-MySqlOption $plainPassword)"
ssl-mode=VERIFY_IDENTITY
ssl-ca="$(Escape-MySqlOption $caFile)"
"@

try {
    [IO.File]::WriteAllText($configPath, $configText, [Text.UTF8Encoding]::new($false))
    $acl = New-Object Security.AccessControl.FileSecurity
    $acl.SetOwner([Security.Principal.NTAccount]::new($currentIdentity))
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetAccessRule([Security.AccessControl.FileSystemAccessRule]::new($currentIdentity, 'FullControl', 'Allow'))
    Set-Acl -LiteralPath $configPath -AclObject $acl

    $probe = Invoke-TiDbQuery @('--execute=SELECT 1')
    if ($probe -ne '1') { throw 'TiDB connection check returned an unexpected response.' }

    $expectedCounts = Get-DumpRowCounts -Path $DumpFile
    if ($VerifyExisting) {
        Confirm-TiDbRowCounts $expectedCounts
        Write-Output "TiDB database '$databaseName' matches the export's table and row counts."
        return
    }

    $existingTables = Invoke-TiDbQuery @("--execute=SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='$databaseName'")
    if ([int]$existingTables -gt 0) {
        throw "The '$databaseName' database already has tables; import stopped to avoid overwriting existing data."
    }

    [void](Invoke-TiDbQuery @("--execute=CREATE DATABASE IF NOT EXISTS $databaseName CHARACTER SET utf8mb4"))

    $startInfo = New-Object Diagnostics.ProcessStartInfo
    $startInfo.FileName = $mysqlExe
    # The dump saves the connection charset and restores it in its footer.
    # Set it explicitly so the Windows console's cp850 is never stored there.
    $startInfo.Arguments = "--defaults-extra-file=`"$configPath`" --default-character-set=utf8mb4 --database=$databaseName --binary-mode=1"
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($startInfo)
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $dumpStream = [IO.File]::OpenRead((Resolve-Path -LiteralPath $DumpFile).Path)
    try {
        $dumpStream.CopyTo($process.StandardInput.BaseStream)
    }
    finally {
        $dumpStream.Dispose()
        $process.StandardInput.Close()
    }
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        $mysqlError = $stderrTask.GetAwaiter().GetResult()
        $errorMatch = [regex]::Match($mysqlError, 'ERROR\s+(?<code>\d+)\s+\((?<state>[^)]+)\)(?:\s+at line\s+(?<line>\d+))?')
        if ($errorMatch.Success) {
            $detail = "MySQL error $($errorMatch.Groups['code'].Value) ($($errorMatch.Groups['state'].Value))"
            # Preserve useful TiDB diagnostics while removing any SQL text or
            # quoted values that the server may echo back in its error message.
            $safeMessage = ($mysqlError -split "`r?`n" | Where-Object { $_ -match '^ERROR\s+' } | Select-Object -First 1)
            if ($safeMessage) {
                $safeMessage = $safeMessage -replace "(?i)\s+near\s+'.*$", ''
                $safeMessage = $safeMessage -replace "'[^']*'", "'[value]'"
                $safeMessage = $safeMessage -replace '"[^"]*"', '"[value]"'
                $safeMessage = $safeMessage -replace '^ERROR\s+\d+\s+\([^)]+\)(?:\s+at line\s+\d+:)?\s*', ''
                if ($safeMessage.Trim()) { $detail += ": $($safeMessage.Trim())" }
            }
            if ($errorMatch.Groups['line'].Success) {
                $failedLine = [int]$errorMatch.Groups['line'].Value
                $detail += " at SQL line $failedLine"
                $failedTable = Get-TableAtSqlLine -Path $DumpFile -TargetLine $failedLine
                if ($failedTable) { $detail += " in table '$failedTable'" }
            }
            throw "TiDB import failed: $detail. The incomplete attempt is in '$databaseName'; the source backup remains available."
        }
        throw "TiDB import failed with exit code $($process.ExitCode); no safe MySQL error code was available. The incomplete attempt is in '$databaseName'; the source backup remains available."
    }

    Confirm-TiDbRowCounts $expectedCounts
    Write-Output "TiDB import completed and verified in '$databaseName'."
}
finally {
    if ($passwordPointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
    }
    $plainPassword = $null
    $configText = $null
    if ($configPath -and (Test-Path -LiteralPath $configPath)) {
        Remove-Item -LiteralPath $configPath -Force -ErrorAction SilentlyContinue
    }
}
