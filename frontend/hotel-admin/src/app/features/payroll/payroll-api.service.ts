import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { IdType } from '../reservations/models/reservation-api';

export type SalaryType = 'MENSUAL' | 'POR_HORA';

export interface Position {
  idPuesto: number;
  nombre: string;
  idRol: number | null;
  activo: boolean;
  empleados: number;
}
export interface EmployeeSummary {
  idEmpleado: number;
  nombreCompleto: string;
  identificacion: string;
  correo: string;
  telefono: string | null;
  idPuesto: number;
  puesto: string;
  tipoSalario: SalaryType;
  montoSalario: number;
  fechaIngreso: string;
  fechaSalida: string | null;
  activo: boolean;
}
export interface Employee extends Omit<EmployeeSummary, 'nombreCompleto'> {
  tipoIdentificacion: IdType;
  nombre: string;
  apellidos: string;
  cuentaIBAN: string | null;
}
export interface EmployeePage {
  total: number;
  pagina: number;
  tamano: number;
  items: EmployeeSummary[];
}
export interface PersonData {
  tipoIdentificacion: IdType;
  identificacion: string;
  nombre: string;
  apellidos: string;
  correo: string;
  telefono: string | null;
}
export interface JobData {
  idPuesto: number;
  tipoSalario: SalaryType;
  montoSalario: number;
  cuentaIBAN: string | null;
  motivoCambio?: string | null; // lo ve el Jefe General si cambia el salario
}
export interface HoursRecord {
  idRegistro: number;
  idEmpleado: number;
  empleado: string;
  fecha: string;
  horasOrdinarias: number;
  horasExtra: number;
  aprobado: boolean;
}
export interface PayrollSummary {
  idPlanilla: number;
  tipoPeriodo: 'QUINCENAL' | 'MENSUAL';
  fechaInicio: string;
  fechaFin: string;
  fechaPago: string;
  estado: string;
  empleados: number;
  totalBruto: number;
  totalDeducciones: number;
  totalNeto: number;
  creadaPor: string;
  aprobadaPor: string | null;
  fechaCreacion: string;
  fechaAprobacion: string | null;
}
export interface PayrollLine {
  idPlanillaDetalle: number;
  idEmpleado: number;
  empleado: string;
  puesto: string;
  salarioBase: number;
  horasOrdinarias: number;
  horasExtra: number;
  montoHorasExtra: number;
  bonificaciones: number;
  salarioBruto: number;
  porcentajeCCSS: number;
  deduccionCCSS: number;
  impuestoRenta: number;
  otrasDeducciones: number;
  salarioNeto: number;
}
export interface Payroll {
  resumen: PayrollSummary;
  lineas: PayrollLine[];
}

@Injectable({ providedIn: 'root' })
export class PayrollApiService {
  private readonly http = inject(HttpClient);

  positions(includeInactive = true) {
    return this.http.get<Position[]>('/api/puestos', {
      params: queryParams({ incluirInactivos: includeInactive }),
    });
  }
  createPosition(value: { nombre: string; idRol: number | null; activo: boolean }) {
    return this.http.post<unknown>('/api/puestos', value);
  }
  updatePosition(id: number, value: { nombre: string; idRol: number | null; activo: boolean }) {
    return this.http.put<void>(`/api/puestos/${id}`, value);
  }

  employees(filters: { texto: string; idPuesto: number | null; activo: boolean | null }, page: number, size: number) {
    return this.http.get<EmployeePage>('/api/empleados', {
      params: queryParams({ ...filters, pagina: page, tamano: size }),
    });
  }
  employee(id: number) {
    return this.http.get<Employee>(`/api/empleados/${id}`);
  }
  registerEmployee(persona: PersonData, empleado: JobData & { fechaIngreso: string }) {
    return this.http.post<Employee>('/api/empleados', { persona, empleado });
  }
  updateJob(id: number, value: JobData) {
    return this.http.put<Employee>(`/api/empleados/${id}/laboral`, value);
  }
  updateContact(id: number, value: { nombre: string; apellidos: string; correo: string; telefono: string | null }) {
    return this.http.put<Employee>(`/api/empleados/${id}/contacto`, value);
  }
  dismiss(id: number, fechaSalida: string) {
    return this.http.post<void>(`/api/empleados/${id}/baja`, { fechaSalida });
  }
  reactivate(id: number) {
    return this.http.post<void>(`/api/empleados/${id}/reactivacion`, {});
  }

  hours(filters: { idEmpleado: number | null; desde: string; hasta: string; aprobado: boolean | null }) {
    return this.http.get<HoursRecord[]>('/api/registro-horas', { params: queryParams(filters) });
  }
  saveHours(value: { idEmpleado: number; fecha: string; horasOrdinarias: number; horasExtra: number }) {
    return this.http.put<void>('/api/registro-horas', value);
  }
  approveHours(idsRegistro: number[]) {
    return this.http.post<void>('/api/registro-horas/aprobacion', { idsRegistro });
  }

  payrolls(filters: { estado: string; anio: number | null }) {
    return this.http.get<PayrollSummary[]>('/api/planillas', { params: queryParams(filters) });
  }
  payroll(id: number) {
    return this.http.get<Payroll>(`/api/planillas/${id}`);
  }
  generate(value: { tipoPeriodo: string; fechaInicio: string; fechaFin: string; fechaPago: string }) {
    return this.http.post<Payroll>('/api/planillas', value);
  }
  adjust(id: number, line: number, value: { bonificaciones: number; impuestoRenta: number; otrasDeducciones: number }) {
    return this.http.put<Payroll>(`/api/planillas/${id}/lineas/${line}`, value);
  }
  approve(id: number) {
    return this.http.post<Payroll>(`/api/planillas/${id}/aprobacion`, {});
  }
  pay(id: number) {
    return this.http.post<Payroll>(`/api/planillas/${id}/pago`, {});
  }
  cancel(id: number) {
    return this.http.post<Payroll>(`/api/planillas/${id}/anulacion`, {});
  }
}
