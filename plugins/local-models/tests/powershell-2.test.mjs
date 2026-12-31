globalThis.ONLY = { shell: 'powershell', part: 1 };
if (process.platform === 'win32') await import('./all.mjs');
