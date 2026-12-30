import {build} from 'esbuild';
import {createHash} from 'node:crypto';
import {mkdirSync,writeFileSync} from 'node:fs';
const result = await build({entryPoints:['viewer.js'],bundle:true,minify:true,write:false,
  legalComments:'external',charset:'ascii',outfile:'viewer.js'});
const script=result.outputFiles.find(f=>f.path.endsWith('.js')).text;
const hash=createHash('sha256').update(script).digest('base64');
const page=`<!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'sha256-${hash}'; img-src blob:; connect-src blob:"><body><script>${script}</script>`;
if (Buffer.byteLength(page,'utf16le')>=2**21) throw Error('NavigateToString size limit');
writeFileSync('viewer.html',page);
mkdirSync('build',{recursive:true});
writeFileSync('build/legal.txt',result.outputFiles.find(f=>f.path.endsWith('.txt'))?.text??'');
