// One JSON line per event. Privacy rule (LLD §19): never log transcripts, audio, keys or nicknames.
// Set CHIKUU_LOG=silent to turn logging off (used by tests).
function write(level, event, fields) {
  if (process.env.CHIKUU_LOG === 'silent') return;
  const line = JSON.stringify({ t: new Date().toISOString(), level, event, ...fields });
  if (level === 'error') console.error(line);
  else console.log(line);
}

export const log = {
  info: (event, fields = {}) => write('info', event, fields),
  warn: (event, fields = {}) => write('warn', event, fields),
  error: (event, fields = {}) => write('error', event, fields),
};
