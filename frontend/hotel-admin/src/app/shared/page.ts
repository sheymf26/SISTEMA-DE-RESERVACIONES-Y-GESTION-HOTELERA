// Página de un listado paginado de la API (ResultadoPaginado)
export interface Page<T> {
  total: number;
  pagina: number;
  tamano: number;
  items: T[];
}
