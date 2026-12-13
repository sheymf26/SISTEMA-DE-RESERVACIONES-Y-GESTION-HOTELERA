import type { CapacitorConfig } from '@capacitor/cli';

// App de huéspedes: identificador propio, separado del panel de administración
const config: CapacitorConfig = {
  appId: 'com.programacionv.hotel.cliente',
  appName: 'Hotel Huéspedes',
  webDir: 'dist/hotel-cliente/browser',
  server: {
    androidScheme: 'https',
    cleartext: false,
  },
};

export default config;
