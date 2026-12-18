#!/usr/bin/env node
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const packageRoot = process.argv[2];
if (!packageRoot) {
  console.error("usage: patch-context-files.mjs <pi-coding-agent-package-root>");
  process.exit(2);
}

const resourceLoader = join(packageRoot, "dist/core/resource-loader.js");
let text = readFileSync(resourceLoader, "utf8");

const oldFunction = `function loadContextFileFromDir(dir) {
    const candidates = ["AGENTS.override.md", "AGENTS.md", "AGENTS.MD", "CLAUDE.md", "CLAUDE.MD"];
    for (const filename of candidates) {
        const filePath = join(dir, filename);
        if (existsSync(filePath)) {
            try {
                if (!statSync(filePath).isFile()) {
                    continue;
                }
                return {
                    path: filePath,
                    content: stripBom(readFileSync(filePath, "utf-8")),
                };
            }
            catch (error) {
                console.error(chalk.yellow(\`Warning: Could not read \${filePath}: \${error}\`));
            }
        }
    }
    return null;
}`;

const newFunction = `function loadContextFilesFromDir(dir) {
    const candidates = ["AGENTS.override.md", "AGENTS.md", "AGENTS.MD", "CLAUDE.md", "CLAUDE.MD"];
    const contextFiles = [];
    const seenFileIdentities = new Set();
    for (const filename of candidates) {
        const filePath = join(dir, filename);
        if (existsSync(filePath)) {
            try {
                const fileStat = statSync(filePath);
                if (!fileStat.isFile()) {
                    continue;
                }
                const fileIdentity = String(fileStat.dev) + ":" + String(fileStat.ino);
                if (seenFileIdentities.has(fileIdentity)) {
                    continue;
                }
                seenFileIdentities.add(fileIdentity);
                contextFiles.push({
                    path: filePath,
                    content: stripBom(readFileSync(filePath, "utf-8")),
                });
            }
            catch (error) {
                console.error(chalk.yellow(\`Warning: Could not read \${filePath}: \${error}\`));
            }
        }
    }
    return contextFiles;
}`;

const oldGlobal = `    const globalContext = loadContextFileFromDir(resolvedAgentDir);
    if (globalContext) {
        contextFiles.push(globalContext);
        seenPathKeys.add(getResourcePathKey(globalContext.path));
    }`;
const newGlobal = `    for (const globalContext of loadContextFilesFromDir(resolvedAgentDir)) {
        const pathKey = getResourcePathKey(globalContext.path);
        if (!seenPathKeys.has(pathKey)) {
            contextFiles.push(globalContext);
            seenPathKeys.add(pathKey);
        }
    }`;

const oldAncestor = `        const contextFile = loadContextFileFromDir(currentDir);
        // Compare the directory's real path, not the file's: a worktree AGENTS.md that
        // symlinks to the main repo's file resolves to the shadowed path itself.
        const isShadowed = shadowedContextFile !== undefined &&
            contextFile !== null &&
            pathsEqual(join(canonicalizePath(currentDir), basename(contextFile.path)), shadowedContextFile);
        if (contextFile && !isShadowed) {
            const pathKey = getResourcePathKey(contextFile.path);
            if (!seenPathKeys.has(pathKey)) {
                ancestorContextFiles.unshift(contextFile);
                seenPathKeys.add(pathKey);
            }
        }`;
const newAncestor = `        // Compare the directory's real path, not the file's: a worktree AGENTS.md that
        // symlinks to the main repo's file resolves to the shadowed path itself.
        const canonicalDir = canonicalizePath(currentDir);
        const dirContextFiles = loadContextFilesFromDir(currentDir).filter((contextFile) => {
            const isShadowed = shadowedContextFile !== undefined &&
                pathsEqual(join(canonicalDir, basename(contextFile.path)), shadowedContextFile);
            return !isShadowed && !seenPathKeys.has(getResourcePathKey(contextFile.path));
        });
        if (dirContextFiles.length > 0) {
            ancestorContextFiles.unshift(...dirContextFiles);
            for (const contextFile of dirContextFiles) {
                seenPathKeys.add(getResourcePathKey(contextFile.path));
            }
        }`;

function replaceOnce(haystack, needle, replacement, label) {
  const count = haystack.split(needle).length - 1;
  if (count !== 1) {
    throw new Error(`expected exactly one ${label} match, found ${count}`);
  }
  return haystack.replace(needle, replacement);
}

text = replaceOnce(text, oldFunction, oldFunction + "\n" + newFunction, "context loader function (insert new)");
text = replaceOnce(text, oldGlobal, newGlobal, "global context load block");
text = replaceOnce(text, oldAncestor, newAncestor, "ancestor context load block");
writeFileSync(resourceLoader, text);
