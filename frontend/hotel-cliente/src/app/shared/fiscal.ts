import { t } from '../core/i18n/idioma';
import { DatosPerfilFiscal } from '../core/api/models';

// Mismas reglas que el panel de administración (la API las vuelve a validar)
export function normalizeFiscal(data: DatosPerfilFiscal): DatosPerfilFiscal {
  return {
    ...data,
    nombreRazonSocial: data.nombreRazonSocial.trim().replace(/\s+/g, ' '),
    nombreComercial: data.nombreComercial?.trim() || null,
    identificacion: data.identificacion.replace(/[\s-]/g, '').toUpperCase(),
    codigoPaisTelefono: data.codigoPaisTelefono.trim().replace(/^\+/, ''),
    telefono: data.telefono.replace(/[\s()\-]/g, ''),
    correo: data.correo.trim().toLowerCase(),
    otrasSenas: data.otrasSenas?.trim() || null,
  };
}

export function fiscalError(value: DatosPerfilFiscal): string | null {
  const d = normalizeFiscal(value);
  if (d.nombreRazonSocial.length < 2 || d.nombreRazonSocial.length > 160) return t('Indica un nombre o razón social de 2 a 160 caracteres.');
  if (d.tipoIdentificacion === 'CEDULA' && !/^[1-9][0-9]{8}$/.test(d.identificacion)) return t('La cédula física debe tener nueve dígitos y no empezar con cero.');
  if (d.tipoIdentificacion === 'CEDULA' && !/^[\p{L}\p{M}][\p{L}\p{M} .'’\-]+$/u.test(d.nombreRazonSocial)) return t('El nombre de una persona física no admite números.');
  if (d.tipoIdentificacion === 'JURIDICA' && !/^[1-9][0-9]{3}[A-Z0-9]{6}$/.test(d.identificacion)) return t('La cédula jurídica debe tener cuatro dígitos y seis caracteres alfanuméricos.');
  if (!/^[0-9]{6}$/.test(d.codigoActividad) || d.codigoActividad === '000000') return t('Indica un código de actividad económica de seis dígitos, distinto de cero.');
  if (!d.provincia || !d.canton || !d.distrito || !d.canton.startsWith(d.provincia) || !d.distrito.startsWith(d.canton)) return t('Selecciona provincia, cantón y distrito.');
  if (!/^[1-9][0-9]{0,2}$/.test(d.codigoPaisTelefono) || !/^[0-9]{8,20}$/.test(d.telefono)) return t('Indica el código de país y un teléfono de 8 a 20 dígitos.');
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(d.correo)) return t('El correo de facturación no es válido.');
  return null;
}
