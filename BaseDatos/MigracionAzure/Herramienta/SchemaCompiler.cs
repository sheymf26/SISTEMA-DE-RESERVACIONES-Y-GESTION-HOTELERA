using System.Text.RegularExpressions;
using Microsoft.Data.SqlClient;
using Microsoft.SqlServer.TransactSql.ScriptDom;

public static class SchemaCompiler{
 public static async Task<string> Prepare(SqlConnection source,string original){
  var map=new Dictionary<string,string?>(StringComparer.OrdinalIgnoreCase);
  const string sql="SELECT s.name Esquema,o.name Tabla,c.name Columna,c.collation_name Intercalacion FROM sys.tables o JOIN sys.schemas s ON s.schema_id=o.schema_id JOIN sys.columns c ON c.object_id=o.object_id WHERE o.is_ms_shipped=0 UNION ALL SELECT s.name,t.name,c.name,c.collation_name FROM sys.table_types t JOIN sys.schemas s ON s.schema_id=t.schema_id JOIN sys.columns c ON c.object_id=t.type_table_object_id WHERE t.is_user_defined=1";
  await using(var cmd=new SqlCommand(sql,source))await using(var r=await cmd.ExecuteReaderAsync())while(await r.ReadAsync())map[r.GetString(0)+"."+r.GetString(1)+"."+r.GetString(2)]=r.IsDBNull(3)?null:r.GetString(3);
  var vars=Regex.Matches(original,"(?im)^[ \\t]*:setvar[ \\t]+(\\w+)[ \\t]+\"([^\"]*)\"").ToDictionary(m=>m.Groups[1].Value,m=>m.Groups[2].Value);
  var text=Regex.Replace(original,"(?m)^[ \\t]*:.*$","");
  text=Regex.Replace(text,@"\$\((\w+)\)",m=>vars.TryGetValue(m.Groups[1].Value,out var v)?v:throw new Exception("Variable SQLCMD no reconocida"));
  text=Regex.Replace(text,@"(?im)^[ \t]*USE[ \t]+\[HotelDB\][ \t]*;?[ \t]*\r?$","");
  if(Regex.IsMatch(text,@"(?im)^[ \t]*(CREATE|ALTER|DROP)[ \t]+DATABASE\b")||Regex.IsMatch(text,@"(?im)^[ \t]*USE[ \t]+"))throw new Exception("El plan contiene instrucciones de base de datos no autorizadas");
  var parser=new TSql170Parser(true);var fragment=parser.Parse(new StringReader(text),out var errors);if(errors.Count>0)throw new Exception("Plan SQL inválido: "+string.Join(";",errors.Take(3).Select(e=>e.Message)));
  var visitor=new CollationVisitor(map);fragment.Accept(visitor);
  foreach(var edit in visitor.Edits.OrderByDescending(e=>e.Offset))text=text.Insert(edit.Offset,edit.Text);
  parser.Parse(new StringReader(text),out errors);if(errors.Count>0)throw new Exception("Adaptación SQL inválida: "+string.Join(";",errors.Take(3).Select(e=>e.Message+" Línea="+e.Line+" Cerca="+text.Substring(Math.Max(0,e.Offset-60),Math.Min(130,text.Length-Math.Max(0,e.Offset-60))).Replace('\n',' '))));
  Console.WriteLine($"Plan compatible: {visitor.Edits.Count} declaraciones explícitas de intercalación; sin ALTER/CREATE/DROP DATABASE.");return text;
 }
 private sealed class CollationVisitor(Dictionary<string,string?> map):TSqlFragmentVisitor{
  public List<(int Offset,string Text)> Edits{get;}=[];
  private void Columns(SchemaObjectName? name,TableDefinition definition){
   foreach(var c in definition.ColumnDefinitions){
    string? collation=null;
    var key=name is null?null:(name.SchemaIdentifier?.Value??"dbo")+"."+name.BaseIdentifier.Value+"."+c.ColumnIdentifier.Value;
    if(key is not null&&map.TryGetValue(key,out var actual))collation=actual;
    else if(c.DataType is SqlDataTypeReference t&&new[]{SqlDataTypeOption.Char,SqlDataTypeOption.VarChar,SqlDataTypeOption.NChar,SqlDataTypeOption.NVarChar,SqlDataTypeOption.Text,SqlDataTypeOption.NText}.Contains(t.SqlDataTypeOption))collation="Modern_Spanish_CI_AS";
    else if(c.DataType is UserDataTypeReference u&&u.Name.BaseIdentifier.Value.Equals("sysname",StringComparison.OrdinalIgnoreCase))collation="Modern_Spanish_CI_AS";
    if(collation is null||c.Collation is not null)continue;
    var expression=(TSqlFragment?)c.DataType??c.ComputedColumnExpression;
    if(expression is null)throw new Exception("Columna textual sin expresión");
    Edits.Add((expression.StartOffset+expression.FragmentLength," COLLATE "+collation));
   }
  }
  public override void ExplicitVisit(CreateTableStatement node){Columns(node.SchemaObjectName,node.Definition);base.ExplicitVisit(node);}
  public override void ExplicitVisit(CreateTypeTableStatement node){Columns(node.Name,node.Definition);base.ExplicitVisit(node);}
  public override void ExplicitVisit(DeclareTableVariableStatement node){Columns(null,node.Body.Definition);base.ExplicitVisit(node);}
 }
}
