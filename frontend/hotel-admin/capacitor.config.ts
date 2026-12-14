import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.programacionv.hotel.admin',
  appName: 'Hotel Paraíso Admin',
  webDir: 'dist/hotel-admin/browser',
  server: {
    androidScheme: 'https',
    cleartext: false,
  },
};

export default config;
