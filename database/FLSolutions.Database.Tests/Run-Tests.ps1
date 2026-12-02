<#
.SYNOPSIS
  Instala tSQLt (si falta), despliega las clases de test y las ejecuta sobre la base de dev.

.DESCRIPTION
  Solo para dev/CI: tSQLt requiere CLR, que Azure SQL Database no soporta.
  Usa System.Data.SqlClient (incluido en .NET Framework), sin depender de sqlcmd ni de SQLPS.
  Cada clase de test corre en su propia conexion: algunas pruebas fijan SESSION_CONTEXT
  en solo lectura y eso no puede deshacerse dentro de la misma sesion.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File database/FLSolutions.Database.Tests/Run-Tests.ps1
  powershell -ExecutionPolicy Bypass -File database/FLSolutions.Database.Tests/Run-Tests.ps1 -TestClass test_reservation_status
#>
[CmdletBinding()]
param(
    [string] $Server = '.\SQLEXPRESS',
    [string] $Database = 'FLSolutions',
    [string] $TestClass = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

function New-Connection([string] $db) {
    $cs = "Server=$Server;Database=$db;Integrated Security=true;TrustServerCertificate=true;Application Name=FLSolutions.Tests"
    $conn = New-Object System.Data.SqlClient.SqlConnection $cs
    $conn.Open()
    return $conn
}

function Invoke-SqlFile([System.Data.SqlClient.SqlConnection] $conn, [string] $path) {
    $text = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
    $batches = [regex]::Split($text, '^\s*GO\s*$', [System.Text.RegularExpressions.RegexOptions]::Multiline)
    foreach ($batch in $batches) {
        if ([string]::IsNullOrWhiteSpace($batch)) { continue }
        $cmd = $conn.CreateCommand()
        $cmd.CommandTimeout = 300
        $cmd.CommandText = $batch
        [void] $cmd.ExecuteNonQuery()
    }
}

function Invoke-Scalar([System.Data.SqlClient.SqlConnection] $conn, [string] $sql) {
    $cmd = $conn.CreateCommand()
    $cmd.CommandText = $sql
    return $cmd.ExecuteScalar()
}

# 1. Instalar tSQLt si no esta en la base.
$conn = New-Connection $Database
try {
    $tsqltObjectId = Invoke-Scalar $conn "SELECT OBJECT_ID('tSQLt.Run')"
    if ($null -eq $tsqltObjectId -or $tsqltObjectId -is [System.DBNull]) {
        Write-Host 'Instalando tSQLt (PrepareServer.sql + tSQLt.class.sql)...'
        Invoke-SqlFile $conn (Join-Path $root 'tSQLt\PrepareServer.sql')
        Invoke-SqlFile $conn (Join-Path $root 'tSQLt\tSQLt.class.sql')
    }

    # 2. Desplegar utilidades y clases de test (cada archivo recrea su clase).
    Get-ChildItem (Join-Path $root 'Tests') -Filter '*.sql' | Sort-Object Name | ForEach-Object {
        Write-Host "Desplegando $($_.Name)"
        Invoke-SqlFile $conn $_.FullName
    }

    # 3. Clases a ejecutar.
    $classes = @()
    $reader = (New-Object System.Data.SqlClient.SqlCommand("SELECT Name FROM tSQLt.TestClasses ORDER BY CASE WHEN Name = 'test_session_context' THEN 1 ELSE 0 END, Name", $conn)).ExecuteReader()
    while ($reader.Read()) { $classes += $reader.GetString(0) }
    $reader.Close()
} finally {
    $conn.Close()
}
if ($TestClass) { $classes = @($TestClass) }

# 4. Ejecutar cada clase en su propia conexion y juntar resultados.
$results = @()
foreach ($class in $classes) {
    $c = New-Connection $Database
    try {
        $cmd = $c.CreateCommand()
        $cmd.CommandTimeout = 600
        $cmd.CommandText = "EXEC tSQLt.Run @TestName = N'$class', @TestResultFormatter = N'tSQLt.NullTestResultFormatter';"
        try { [void] $cmd.ExecuteNonQuery() } catch { }   # tSQLt.Run lanza error si algun test falla; el detalle se lee abajo
        $r = (New-Object System.Data.SqlClient.SqlCommand("SELECT Class, TestCase, Result, ISNULL(Msg, '') AS Msg FROM tSQLt.TestResult ORDER BY Id", $c)).ExecuteReader()
        while ($r.Read()) {
            $results += [pscustomobject]@{ Class = $r.GetString(0); Test = $r.GetString(1); Result = $r.GetString(2); Msg = $r.GetString(3) }
        }
        $r.Close()
    } finally {
        $c.Close()
    }
}

$results | Format-Table Class, Test, Result -AutoSize | Out-String -Width 220 | Write-Host
$failed = @($results | Where-Object { $_.Result -ne 'Success' })
foreach ($f in $failed) { Write-Host "[$($f.Result)] $($f.Class).$($f.Test): $($f.Msg)" -ForegroundColor Red }
Write-Host ("Total: {0}  OK: {1}  Fallidos: {2}" -f $results.Count, ($results.Count - $failed.Count), $failed.Count)
if ($failed.Count -gt 0 -or $results.Count -eq 0) { exit 1 } else { exit 0 }
