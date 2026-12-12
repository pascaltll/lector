// Arranca el servidor WebDAV REAL del plugin de Obsidian sobre una carpeta, para las pruebas de contrato.
// uso: node servidor.mjs <carpeta Biblioteca> <archivo donde escribir el puerto>
// Se cierra solo cuando se cierra su entrada estándar (así no queda colgado si la prueba termina mal).
// El código del plugin vive en otro repositorio (privado): se busca en $OBSIDIAN_LECTOR o ~/Code/obsidian-lector.
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import os from "node:os";
import { pathToFileURL } from "node:url";

const repo = process.env.OBSIDIAN_LECTOR || path.join(os.homedir(), "Code/obsidian-lector");
const { createServer } = await import(pathToFileURL(path.join(repo, "src/sync/server.js")).href);
const [root, portFile] = process.argv.slice(2);
const server = createServer({ http, fs, path, crypto }, { root, user: "u", password: "p", onEvent: () => {}, pair: null, copyEvery: 0, requireIfMatch: !!process.env.REQUIRE_IF_MATCH });
await new Promise((r) => server.listen(0, "127.0.0.1", r));
fs.writeFileSync(portFile, String(server.address().port));
process.stdin.resume();
process.stdin.on("end", () => { server.closeAllConnections?.(); server.close(); process.exit(0); });
