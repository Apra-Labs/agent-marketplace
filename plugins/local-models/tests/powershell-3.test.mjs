globalThis.ONLY = { shell: 'powershell', part: 2 };
if (process.platform === 'win32') await import('./all.mjs');
