// Contratos de la API (JSON camelCase). Fechas sin hora: 'AAAA-MM-DD'

export interface UsuarioSesion {
  idUsuario: number;
  nombreUsuario: string;
  nombre: string;
  apellidos: string;
  correo: string;
  debeCambiarPassword: boolean;
  accesoSistema: boolean;
  accesoApp: boolean;
  fotoUrl?: string | null;
}

export interface RespuestaSesion {
  accessToken: string;
  expiraEn: string;
  refreshToken: string | null;
  refreshExpiraEn: string;
  usuario: UsuarioSesion;
}

export interface DatosPersona {
  tipoIdentificacion: 'CEDULA' | 'DIMEX' | 'PASAPORTE';
  identificacion: string;
  nombre: string;
  apellidos: string;
  correo: string;
  telefono?: string | null;
}

export interface Perfil {
  idUsuario: number;
  nombreUsuario: string;
  nombre: string;
  apellidos: string;
  correo: string;
  telefono: string | null;
  debeCambiarPassword: boolean;
  fotoUrl: string | null;
}

// Catálogo y disponibilidad

export interface AmenidadResumen { idAmenidad?: number; codigo?: string; nombre: string }

export interface TipoHabitacionPublico {
  idTipoHabitacion: number;
  nombre: string;
  descripcion: string | null;
  capacidadBase: number;
  capacidadMaxima: number;
  cantidadCamas: number | null;
  tipoCama: string | null;
  metrosCuadrados: number | null;
  precioNoche: number;
  precioPersonaExtra: number;
  amenidades: AmenidadResumen[];
}

export interface AmenidadDisponible { codigo: string; nombre: string; esExtra: boolean }

export interface DisponibilidadTipo {
  idTipoHabitacion: number;
  tipo: string;
  descripcion: string | null;
  capacidadBase: number;
  capacidadMaxima: number;
  cantidadCamas: number;
  tipoCama: string;
  metrosCuadrados: number | null;
  precioBaseNoche: number;
  precioBasePersonaExtra: number;
  subtotalEstimado: number;
  disponibles: number;
  habitaciones: { idHabitacion: number; codigo: string; edificio: string; piso: number; amenidades: AmenidadDisponible[] }[];
}

export interface PoliticaVigente {
  version: number;
  codigo: string;
  descripcion: string;
  aceptacionObligatoria: boolean;
}

// Reservaciones

export interface HabitacionSolicitada {
  idHabitacion?: number | null;
  idTipoHabitacion: number;
  adultos: number;
  ninos: number;
}

export interface PreferenciaFactura {
  modalidad: 'NORMAL' | 'ELECTRONICA_SIMULADA';
  idPerfilFiscal?: number | null;
}

export interface SolicitudReserva {
  fechaEntrada: string;
  fechaSalida: string;
  habitaciones: HabitacionSolicitada[];
  codigoDescuento?: string | null;
  observaciones?: string | null;
  versionPoliticaAceptada: number;
  aceptaPolitica: boolean;
  facturacion?: PreferenciaFactura | null;
}

export interface LineaReserva {
  idReservaHabitacion: number;
  idHabitacion: number;
  habitacion: string;
  tipoHabitacion: string;
  fechaDesde: string;
  fechaHasta: string;
  adultos: number;
  ninos: number;
  personasExtra: number;
  noches: number;
  precioNoche: number;
  montoTotal: number;
  estado: string;
}

export interface Abono {
  numero: number;
  concepto: string;
  montoProgramado: number;
  montoPagado: number;
  saldoPendiente: number;
  fechaLimite: string;
  estado: string;
  fechaPago: string | null;
}

export interface Pago {
  idPago: number;
  tipoMovimiento: string;
  metodo: string;
  monto: number;
  referencia: string | null;
  anulado: boolean;
  fecha: string;
}

export interface Cancelacion {
  fechaCancelacion: string;
  porcentajeAplicado: number;
  montoPagado: number;
  montoRetenido: number;
  montoReembolso: number;
  motivo: string;
}

export interface Devolucion {
  estado: string;
  maximoReembolsable: number;
  montoProcesado: number | null;
  metodo: string;
}

export interface EstadoOperativo {
  situacion: string;
  estadoPago: string;
  saldoPorCobrar: number;
  saldoAFavor: number;
  checkInRealUtc: string | null;
  checkOutRealUtc: string | null;
}

export interface ReservaDetalle {
  idReserva: number;
  codigoReserva: string;
  estado: string;
  canal: string;
  fechaEntrada: string;
  fechaSalida: string;
  noches: number;
  descuento: string | null;
  subtotal: number;
  montoDescuento: number;
  montoImpuesto: number;
  total: number;
  porcentajeAnticipo: number;
  anticipoRequerido: number;
  montoPagado: number;
  saldoAnticipo: number;
  saldoTotal: number;
  fechaExpiracion: string | null;
  observaciones: string | null;
  fechaCreacion: string;
  habitaciones: LineaReserva[];
  planAbonos: Abono[];
  pagos: Pago[];
  cancelacion: Cancelacion | null;
  devolucionCancelacion?: Devolucion | null;
  condicionesPolitica?: { version: number; descripcion: string; fechaAceptacionUtc: string | null } | null;
  preferenciaFacturacion?: PreferenciaFactura | null;
  operacion?: EstadoOperativo | null;
}

export interface ReservaResumen {
  idReserva: number;
  codigoReserva: string;
  estado: string;
  fechaEntrada: string;
  fechaSalida: string;
  habitaciones: string[];
  total: number;
  montoPagado: number;
  saldoTotal: number;
  fechaExpiracion: string | null;
  fechaCreacion: string;
  operacion?: EstadoOperativo | null;
}

export interface Pagina<T> { total: number; pagina: number; tamano: number; items: T[] }

export interface CalculoCancelacion {
  horasAntelacion: number;
  politica: string | null;
  porcentajeAplicado: number;
  esFrecuente: boolean;
  montoPagado: number;
  montoRetenido: number;
  montoReembolso: number;
  maximoReembolsable: number;
}

export interface SolicitudPagoTarjeta {
  monto: number;
  titular: string;
  numeroTarjeta: string;
  mesVencimiento: number;
  anioVencimiento: number;
  cvv: string;
}

// Servicio a la habitación

export interface ProductoMenu { idProducto: number; nombre: string; descripcion: string | null; precio: number; minutosPreparacion: number }
export interface CategoriaMenu { idCategoria: number; nombre: string; productos: ProductoMenu[] }

export interface HabitacionEstadia {
  idReservaHabitacion: number;
  idReserva: number;
  codigoReserva: string;
  habitacion: string;
  fechaSalida: string;
}

export type DestinoPedido = 'HABITACION' | 'RESTAURANTE' | 'PISCINA';

export interface SolicitudPedido {
  idReservaHabitacion: number;
  items: { idProducto: number; cantidad: number }[];
  notas?: string | null;
  destino: DestinoPedido;
  ubicacion?: string | null;
}

export interface SeguimientoPedido {
  idPedido: number;
  idReservaHabitacion: number;
  habitacion: string;
  estado: string;
  etapa: number;
  fechaPedido: string;
  subtotal: number;
  cargoServicio: number;
  impuesto: number;
  total: number;
  minutosRestantes: number | null;
  horaEstimadaEntrega: string | null;
  progreso: number | null;
  puedeCancelarse: boolean;
}

export interface PedidoDetalle {
  seguimiento: SeguimientoPedido;
  idReserva: number;
  codigoReserva: string;
  notas: string | null;
  motivoCancelacion: string | null;
  facturado: boolean;
  lineas: { idProducto: number; producto: string; cantidad: number; precioUnitario: number; subtotal: number }[];
  historial: { estadoAnterior: string | null; estadoNuevo: string; fecha: string }[];
  destino: DestinoPedido;
  ubicacion: string | null;
}

// Facturación

export interface FacturaResumen {
  idFactura: number;
  numeroFactura: string;
  tipoDocumento: string;
  consecutivo: string;
  codigoReserva: string;
  idReserva: number;
  fechaEmision: string;
  total: number;
  estado: string;
  estadoHacienda: string;
  modalidad: string;
}

export interface LineaFactura {
  numeroLinea: number;
  descripcion: string;
  cantidad: number;
  precioUnitario: number;
  montoDescuento: number;
  montoImpuesto: number;
  totalLinea: number;
}

export interface FacturaDetalle {
  idFactura: number;
  numeroFactura: string;
  tipoDocumento: string;
  consecutivo: string;
  clave: string;
  condicionVenta: string;
  medioPago: string | null;
  codigoReserva: string;
  idReserva: number;
  receptorNombre: string;
  receptorIdentificacion: string;
  receptorCorreo: string;
  fechaEmision: string;
  subtotal: number;
  descuento: number;
  impuesto: number;
  total: number;
  estado: string;
  estadoHacienda: string;
  mensajeHacienda: string | null;
  tieneXml: boolean;
  lineas: LineaFactura[];
}

export interface PerfilFiscal {
  idPerfilFiscal: number;
  nombreRazonSocial: string;
  nombreComercial: string | null;
  tipoIdentificacion: 'CEDULA' | 'JURIDICA';
  identificacion: string;
  codigoActividad: string;
  provincia: string;
  provinciaNombre: string;
  canton: string;
  cantonNombre: string;
  distrito: string;
  distritoNombre: string;
  otrasSenas: string | null;
  codigoPaisTelefono: string;
  telefono: string;
  correo: string;
}

export interface DatosPerfilFiscal {
  nombreRazonSocial: string;
  tipoIdentificacion: 'CEDULA' | 'JURIDICA';
  identificacion: string;
  codigoActividad: string;
  provincia: string;
  canton: string;
  distrito: string;
  codigoPaisTelefono: string;
  telefono: string;
  correo: string;
  nombreComercial?: string | null;
  otrasSenas?: string | null;
}

export interface UnidadTerritorial { codigo: string; nombre: string }

// Llave digital del titular (019). El token solo llega al emitirla: la app lo guarda en el teléfono
export interface LlaveHabitacion {
  idReservaHabitacion: number;
  habitacion: string;
  fechaDesde: string;
  fechaHasta: string;
  idTarjeta: number | null;
  codigoTarjeta: string | null;
  validaHasta: string | null;
}

export interface LlaveEmitida {
  idTarjeta: number;
  idReservaHabitacion: number;
  habitacion: string;
  codigoTarjeta: string;
  token: string;
  validaHasta: string;
}

// Vehículo anunciado para el parqueo; espacio y entrada solo si ya está dentro
export interface VehiculoReserva {
  idVehiculo: number;
  placa: string;
  tipoVehiculo: string;
  descripcion: string | null;
  fechaRegistro: string;
  espacio: string | null;
  zona: string | null;
  fechaEntrada: string | null;
}

export interface SolicitudVehiculo { placa: string; tipoVehiculo: string; descripcion: string | null }
