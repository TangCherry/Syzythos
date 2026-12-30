import { generateKeyPairSync } from 'node:crypto';
import { chmodSync, mkdtempSync, realpathSync, rmdirSync, unlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { isAbsolute, join, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

if (process.argv.length !== 3 || process.argv[2] !== '--confirm-new-pair') {
  console.error('Uso: node scripts/configure-vapid.mjs --confirm-new-pair');
  console.error('Genera un nuevo par; no lo repitas sin planear una rotación.');
  process.exitCode = 1;
} else {
  let directory;
  let privateFile;
  try {
    const repository = realpathSync(fileURLToPath(new URL('../', import.meta.url)));
    const temporaryRoot = realpathSync(tmpdir());
    const location = relative(repository, temporaryRoot);
    if (!location || (!isAbsolute(location) && location !== '..' && !location.startsWith(`..${sep}`))) {
      throw new Error('El directorio temporal debe estar fuera del repositorio.');
    }

    directory = mkdtempSync(join(temporaryRoot, 'syzythos-vapid-'));
    chmodSync(directory, 0o700);
    privateFile = join(directory, 'vapid-private-key.txt');

    const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
    const publicJwk = publicKey.export({ format: 'jwk' });
    const privateJwk = privateKey.export({ format: 'jwk' });
    const publicBytes = Buffer.concat([
      Buffer.from([4]),
      Buffer.from(publicJwk.x, 'base64url'),
      Buffer.from(publicJwk.y, 'base64url')
    ]);
    writeFileSync(privateFile, privateJwk.d, { mode: 0o600, flag: 'wx' });
    chmodSync(privateFile, 0o600);

    console.log(`VAPID_PUBLIC_KEY=${publicBytes.toString('base64url')}`);
    console.log(`Archivo temporal privado: ${privateFile}`);
    console.log('Copia la clave privada al Dashboard y elimina el archivo y su directorio.');
  } catch (error) {
    console.error(`No se pudo preparar el par VAPID: ${error.message}`);
    if (directory) {
      try {
        if (privateFile) {
          try {
            unlinkSync(privateFile);
          } catch (cleanupError) {
            if (cleanupError.code !== 'ENOENT') throw cleanupError;
          }
        }
        rmdirSync(directory);
      } catch {
        console.error(`No se pudo limpiar el directorio temporal; elimínalo manualmente: ${directory}`);
      }
    }
    process.exitCode = 1;
  }
}
