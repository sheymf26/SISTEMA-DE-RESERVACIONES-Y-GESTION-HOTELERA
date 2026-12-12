param(
 [Parameter(Mandatory=$true)][ValidatePattern('^(HotelDB|HotelDB_Compat010_Prueba_[A-Za-z0-9_]+)$')][string]$BaseDatos,
 [Parameter(Mandatory=$true)][string]$Respaldo,
 [string]$ArchivoSql=(Join-Path $PSScriptRoot '011_Compatibilidad_Legado_y_010.sql')
)
$ErrorActionPreference='Stop'
$conexion=[System.Data.SqlClient.SqlConnection]::new("Server=Jafet\SQLEXPRESS;Database=$BaseDatos;Integrated Security=True;TrustServerCertificate=True;Application Name=HotelCompatibilidadLocal")
$conexion.Open(); $transaccion=$null
function Comando([string]$sql) { $c=$conexion.CreateCommand();$c.CommandText=$sql;$c.CommandTimeout=180;if($transaccion){$c.Transaction=$transaccion};return $c }
function Escalar([string]$sql){$c=Comando $sql;try{return $c.ExecuteScalar()}finally{$c.Dispose()}}
function Ejecutar([string]$sql){$c=Comando $sql;try{[void]$c.ExecuteNonQuery()}finally{$c.Dispose()}}
function Citar([string]$s){return '['+$s.Replace(']',']]')+']'}
function LeerFilas([string]$sql){$c=Comando $sql;try{$r=$c.ExecuteReader();$filas=[System.Collections.Generic.List[object]]::new();while($r.Read()){$f=@{};for($i=0;$i -lt $r.FieldCount;$i++){$f[$r.GetName($i)]=if($r.IsDBNull($i)){$null}else{$r.GetValue($i)}};$filas.Add($f)};$r.Dispose();return ,$filas}finally{$c.Dispose()}}
try {
 if((Escalar 'SELECT @@SERVERNAME') -ne 'Jafet\SQLEXPRESS' -or (Escalar 'SELECT DB_NAME()') -ne $BaseDatos){throw 'Instancia o base incorrecta.'}
 $ruta=$Respaldo.Replace("'","''")
 # Verificación del archivo y procedencia, no sustituye la restauración y ensayos previos.
 if((Escalar "SELECT COUNT(*) FROM msdb.dbo.backupset s JOIN msdb.dbo.backupmediafamily f ON f.media_set_id=s.media_set_id WHERE f.physical_device_name=N'$ruta' AND s.database_name='HotelDB' AND s.type='D' AND s.has_backup_checksums=1") -eq 0){throw 'El respaldo completo de HotelDB con CHECKSUM no figura en msdb.'}
 Ejecutar "RESTORE VERIFYONLY FROM DISK=N'$ruta' WITH CHECKSUM;"
 $version11=Escalar 'SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=11'
 if($version11 -eq 1){
  if((Escalar "SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version=10") -ne 1 -or (Escalar "SELECT OBJECT_ID('rep.sp_ResumenDia','P')") -is [DBNull]){throw 'Registro 11 inconsistente; requiere revisión.'}
  Write-Output 'Versiones 10 y 11 ya aplicadas. No se ejecutó nuevamente la migración.';return
 }
 $transaccion=$conexion.BeginTransaction([System.Data.IsolationLevel]::Serializable)
 Ejecutar "DECLARE @r int;EXEC @r=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;IF @r<0 THROW 51105,N'No se obtuvo bloqueo',1;"
 # Guarda únicamente huellas SHA256 de los valores de las columnas originales.
 $columnas=LeerFilas "SELECT s.name Esquema,t.name Tabla,c.name Columna FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.columns c ON c.object_id=t.object_id ORDER BY s.name,t.name,c.column_id"
 $tablas=@{};foreach($c in $columnas){$clave=(Citar $c.Esquema)+'.'+(Citar $c.Tabla);if(!$tablas.ContainsKey($clave)){$tablas[$clave]=[System.Collections.Generic.List[string]]::new()};$tablas[$clave].Add((Citar $c.Columna))}
 function Huellas([string]$tabla){
  $cols=($tablas[$tabla] | ForEach-Object {'t.'+$_}) -join ','
  $filas=LeerFilas "SELECT (SELECT $cols FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) Fila FROM $tabla t WITH(HOLDLOCK)"
  $hashes=@{};foreach($f in $filas){$bytes=[System.Text.Encoding]::UTF8.GetBytes($f.Fila);$h=[Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($bytes));if(!$hashes.ContainsKey($h)){$hashes[$h]=0};$hashes[$h]++};return $hashes
 }
 $antes=@{};foreach($t in $tablas.Keys){$antes[$t]=Huellas $t}
 $contenido=Get-Content -LiteralPath $ArchivoSql -Raw -Encoding utf8
 $lotes=[regex]::Split($contenido,'(?im)^\s*GO\s*\r?$')
 $numero=0
 foreach($lote in $lotes){if([string]::IsNullOrWhiteSpace($lote)){continue};$numero++;try{Ejecutar $lote}catch{throw "Lote ${numero}: $($_.Exception.Message)"}}
 $permitidas=@('[dbo].[Parametro]','[dbo].[TransicionEstado]','[dbo].[VersionEsquema]')
 foreach($t in $tablas.Keys){$despues=Huellas $t;foreach($h in $antes[$t].Keys){if(!$despues.ContainsKey($h) -or $despues[$h] -lt $antes[$t][$h]){throw "Cambió o desapareció una fila original de $t. Se revierte toda la actualización."}};if($t -notin $permitidas -and (($despues.Values | Measure-Object -Sum).Sum -ne ($antes[$t].Values | Measure-Object -Sum).Sum)){throw "Se agregaron filas inesperadas en $t"}}
 if((Escalar 'SELECT COUNT(*) FROM hab.Habitacion') -ne 240){throw 'El inventario no conserva 240 habitaciones.'}
 $errores=LeerFilas 'DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS'
 if($errores.Count -ne 0){throw 'CHECKCONSTRAINTS encontró violaciones.'}
 if((Escalar 'SELECT COUNT(*) FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1') -ne 0){throw 'Existen llaves no confiables o deshabilitadas.'}
 $transaccion.Commit();$transaccion.Dispose();$transaccion=$null
 Write-Output "Actualización confirmada en $BaseDatos. $($tablas.Count) tablas originales verificadas por SHA256; ninguna fila anterior alterada o eliminada."
 Write-Output 'Habitaciones: 240. Versiones 10 y 11 registradas. Llaves foráneas habilitadas y confiables.'
 Ejecutar "DBCC CHECKDB (N'$BaseDatos') WITH NO_INFOMSGS,ALL_ERRORMSGS;"
} finally {if($transaccion){try{$transaccion.Rollback()}catch{};$transaccion.Dispose()};$conexion.Dispose()}
