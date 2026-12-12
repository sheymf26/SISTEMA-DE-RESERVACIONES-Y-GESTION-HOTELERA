using Hotel.Dominio.Entidades;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Contexto;

public partial class HotelDbContext
{
    public DbSet<HabitacionFoto> HabitacionFoto => Set<HabitacionFoto>();
    public DbSet<Hotel.LogicaNegocio.Recepcion.EstadoOperativoReserva> EstadosOperativos => Set<Hotel.LogicaNegocio.Recepcion.EstadoOperativoReserva>();

    partial void OnModelCreatingPartial(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<Hotel.LogicaNegocio.Recepcion.EstadoOperativoReserva>(e => {
            e.HasNoKey().ToView("vEstadosOperativosReserva", "res");
            e.Property(x => x.SaldoPorCobrar).HasPrecision(12, 2);
            e.Property(x => x.SaldoAFavor).HasPrecision(12, 2);
            e.Property(x => x.PorcentajeNoShow).HasPrecision(5, 2);
            e.Property(x => x.RetencionNoShow).HasPrecision(12, 2);
        });
        // Persona puede sincronizar columnas conservadas del esquema anterior mediante un trigger.
        modelBuilder.Entity<Persona>().ToTable("Persona", "dbo", tabla => tabla.UseSqlOutputClause(false));
        modelBuilder.Entity<HabitacionFoto>(entity =>
        {
            entity.ToTable("HabitacionFoto", "hab");
            entity.HasKey(f => f.IdFoto);
            entity.Property(f => f.RutaArchivo).HasMaxLength(100).IsUnicode(false);
            entity.Property(f => f.FechaRegistro).HasDefaultValueSql("SYSUTCDATETIME()").HasPrecision(0);
            entity.HasOne<Habitacion>().WithMany().HasForeignKey(f => f.IdHabitacion).OnDelete(DeleteBehavior.Restrict);
            entity.HasIndex(f => f.IdHabitacion).IsUnique().HasFilter("[EsPrincipal] = 1");
        });
    }
}
