using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Abstracciones;

//Página de resultados de un procedimiento que devuelve TotalFilas (COUNT(*) OVER ()) en cada fila
public sealed record ResultadoPaginado<T>(int Total, int Pagina, int Tamano, List<T> Items)
{
    public static ResultadoPaginado<T> Desde(IReadOnlyList<T> filas, int pagina, int tamano, Func<T, int> total) =>
        new(filas.Count == 0 ? 0 : total(filas[0]), pagina, tamano, filas.ToList());
}

public class FiltroPaginado
{
    [Range(1, int.MaxValue)] public int Pagina { get; init; } = 1;
    [Range(1, 100)] public int Tamano { get; init; } = 50;
}
