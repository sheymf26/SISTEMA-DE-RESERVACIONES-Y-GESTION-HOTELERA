import photographs from '../../../../public/assets/presentacion/fotografias-menu.json';

// Catálogo ilustrativo local: no depende de identificadores de otra base ni de enlaces remotos.
// Los productos nuevos o renombrados conservan su funcionamiento aunque no tengan fotografía.
const normalize = (name: string) => name.normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().replace(/\s+/g, ' ').toLowerCase();
const byName = new Map(photographs.map(photo => [normalize(photo.nombre), photo]));
export const menuPhotos = photographs;
export const menuPhoto = (name: string) => byName.get(normalize(name)) ?? null;
