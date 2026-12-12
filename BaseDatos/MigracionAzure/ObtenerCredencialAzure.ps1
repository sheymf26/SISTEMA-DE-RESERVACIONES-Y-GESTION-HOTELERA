$ErrorActionPreference='Stop'
Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class CredencialHotelAzure {
 [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
 public struct Info { public int Size; public IntPtr Parent; public string Message; public string Caption; public IntPtr Banner; }
 [DllImport("credui.dll",CharSet=CharSet.Unicode)]
 public static extern int CredUIPromptForCredentials(ref Info info,string target,IntPtr reserved,int error,StringBuilder user,int maxUser,StringBuilder password,int maxPassword,ref bool save,int flags);
}
'@
$dir=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'HotelDB-Migracion-Azure')
if(!(Test-Path -LiteralPath $dir)){New-Item -ItemType Directory -Path $dir | Out-Null}
$acl=[Security.AccessControl.DirectorySecurity]::new()
$acl.SetAccessRuleProtection($true,$false)
$usuarioActual=[Security.Principal.WindowsIdentity]::GetCurrent().User
$acl.SetOwner($usuarioActual)
foreach($sid in @($usuarioActual,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'),[Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))){$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))}
Set-Acl -LiteralPath $dir -AclObject $acl
$ruta=Join-Path $dir 'credencial-azure.xml'
if(Test-Path -LiteralPath $ruta){Write-Output 'Ya existe la credencial DPAPI protegida. No se sobrescribió.';exit 0}
$info=[CredencialHotelAzure+Info]::new()
$info.Size=[Runtime.InteropServices.Marshal]::SizeOf($info)
$info.Message="Acceso a hotel-sql-progra-2026.database.windows.net / HotelDB. Introduce tu usuario SQL y contraseña. Se protegerán con Windows DPAPI; no se mostrarán ni quedarán en el historial."
$info.Caption='HotelDB: conexión segura a Azure SQL'
$nombre=[Text.StringBuilder]::new(513)
$passwordBuffer=[Text.StringBuilder]::new(513)
$guardar=$false
$codigo=[CredencialHotelAzure]::CredUIPromptForCredentials([ref]$info,'hotel-sql-progra-2026.database.windows.net',[IntPtr]::Zero,0,$nombre,513,$passwordBuffer,513,[ref]$guardar,(0x40000 -bor 0x80 -bor 0x2))
if($codigo -eq 1223){throw 'Entrada de credencial cancelada. No se modificó Azure.'}
if($codigo -ne 0){throw "No se pudo abrir la entrada protegida de Windows: $codigo"}
if($nombre.Length -eq 0 -or $passwordBuffer.Length -eq 0){throw 'Falta el usuario o la contraseña.'}
$segura=[Security.SecureString]::new()
for($i=0;$i -lt $passwordBuffer.Length;$i++){$segura.AppendChar($passwordBuffer[$i]);$passwordBuffer[$i]=[char]0}
$passwordBuffer.Clear() | Out-Null
$segura.MakeReadOnly()
$credencial=[pscredential]::new($nombre.ToString(),$segura)
$credencial | Export-Clixml -LiteralPath $ruta -Depth 3
Write-Output 'Credencial guardada cifrada con DPAPI y acceso restringido, fuera del repositorio. No se mostró la contraseña.'
