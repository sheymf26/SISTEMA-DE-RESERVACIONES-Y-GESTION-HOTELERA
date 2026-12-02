namespace Hotel.Dominio.Entidades;

public sealed class HabitacionFoto
{
    public int IdFoto { get; set; }
    public int IdHabitacion { get; set; }
    public string RutaArchivo { get; set; } = null!;
    public bool EsPrincipal { get; set; }
    public int OrdenVisualizacion { get; set; }
    public DateTime FechaRegistro { get; set; }
}
