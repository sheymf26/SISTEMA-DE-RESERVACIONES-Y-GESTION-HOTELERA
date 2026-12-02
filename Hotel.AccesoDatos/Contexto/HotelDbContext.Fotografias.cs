using Hotel.Dominio.Entidades;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Contexto;

public partial class HotelDbContext
{
    public DbSet<HabitacionFoto> HabitacionFoto => Set<HabitacionFoto>();

    partial void OnModelCreatingPartial(ModelBuilder modelBuilder)
    {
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
