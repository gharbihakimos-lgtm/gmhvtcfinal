// Only clear entries owned by the admin interface.
export async function clearInterfaceCache() {
  for (const storage of [window.localStorage, window.sessionStorage]) {
    const keys = Array.from({ length: storage.length }, (_, i) => storage.key(i))
      .filter((key): key is string => key !== null && key.startsWith('gmh-admin-cache:'));
    keys.forEach(key => storage.removeItem(key));
  }
  if ('caches' in window) {
    const names = await window.caches.keys();
    await Promise.all(names.filter(name => name.startsWith('gmh-admin-')).map(name => window.caches.delete(name)));
  }
  await fetch(window.location.href, { cache: 'reload' });
  window.location.reload();
}
