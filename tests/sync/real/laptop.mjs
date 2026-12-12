// La «laptop» REAL para las pruebas de contrato: ejecuta `src/removed.js` del plugin de Obsidian (lápidas, altas,
// libros desaparecidos) sobre la carpeta Biblioteca de la prueba, con un `adapter` mínimo como el de Obsidian.
// uso: node laptop.mjs <carpeta Biblioteca> <hora en segundos> <op> [claves…]
//   added <clave>            evento «create» de Obsidian (un libro aparece)
//   deleted <clave>          evento «delete»
//   renamed <vieja> <nueva>  evento «rename»
//   open                     al abrir Obsidian: reconcileBooks
// Lo que se copia de `main.js` (no se puede importar sin Obsidian): trackBook y reconcileBooks, abajo.
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { pathToFileURL } from "node:url";

const repo = process.env.OBSIDIAN_LECTOR || path.join(os.homedir(), "Code/obsidian-lector");
const { createRemoved, bookKey, vanished } = await import(pathToFileURL(path.join(repo, "src/removed.js")).href);
const [root, seconds, op, ...keys] = process.argv.slice(2);
const seenFile = path.join(root, "..", "seen.json");
const seen = fs.existsSync(seenFile) ? JSON.parse(fs.readFileSync(seenFile, "utf8")) : [];
const save = () => fs.writeFileSync(seenFile, JSON.stringify([...new Set(seen)]));

const adapter = {
  read: async (file) => fs.readFileSync(path.join(root, file.replace(/^Biblioteca\//, "")), "utf8"),
  write: async (file, data) => fs.writeFileSync(path.join(root, file.replace(/^Biblioteca\//, "")), data),
};
const removed = createRemoved(adapter, () => Number(seconds) * 1000);
const vaultPath = (key) => `Biblioteca/${key}`;

// main.js › trackBook
function trackBook(p, present) {
  const key = bookKey(p);
  if (!key) return;
  const i = seen.indexOf(key);
  if (present && i < 0) seen.push(key);
  else if (!present && i >= 0) seen.splice(i, 1);
}

// los libros que hay ahora en disco (lo que devuelve vault.getFiles())
function files() {
  const out = [];
  const walk = (dir, rel) => {
    for (const e of fs.existsSync(dir) ? fs.readdirSync(dir, { withFileTypes: true }) : []) {
      if (e.isDirectory()) walk(path.join(dir, e.name), `${rel}${e.name}/`);
      else out.push(`${rel}${e.name}`);
    }
  };
  walk(root, "");
  return out.map((f) => bookKey(vaultPath(f))).filter(Boolean);
}

let result = {};
if (op === "added") { trackBook(vaultPath(keys[0]), true); await removed.restored(vaultPath(keys[0])); }
else if (op === "deleted") { trackBook(vaultPath(keys[0]), false); await removed.removed(vaultPath(keys[0])); }
else if (op === "renamed") { trackBook(vaultPath(keys[0]), false); trackBook(vaultPath(keys[1]), true); await removed.renamed(vaultPath(keys[1]), vaultPath(keys[0])); }
else if (op === "open") {
  // main.js › reconcileBooks
  const current = files();
  const { gone, suspicious, count } = vanished(seen, current);
  result = { suspicious, count, gone: gone.length };
  if (!suspicious) {
    for (const key of gone) await removed.removed(vaultPath(key));
    seen.length = 0; seen.push(...new Set(current));
  }
}
await removed.idle();
save();
console.log(JSON.stringify(result));
