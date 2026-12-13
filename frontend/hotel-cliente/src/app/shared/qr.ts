import qrcode from 'qrcode-generator';

// QR como un solo trazo SVG (sin innerHTML): cada módulo oscuro es un cuadro de 1x1 dentro de un margen de 4
export function qrSvg(texto: string): { lado: number; trazo: string } {
  const qr = qrcode(0, 'M');
  qr.addData(texto, 'Byte');
  qr.make();
  const n = qr.getModuleCount();
  let trazo = '';
  for (let fila = 0; fila < n; fila++) {
    for (let col = 0; col < n; col++) if (qr.isDark(fila, col)) trazo += `M${col + 4} ${fila + 4}h1v1h-1z`;
  }
  return { lado: n + 8, trazo };
}
