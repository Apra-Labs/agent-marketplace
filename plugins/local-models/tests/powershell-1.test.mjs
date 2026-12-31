globalThis.ONLY = { shell: 'powershell', part: 0 };
if (process.platform === 'win32') await import('./all.mjs');
