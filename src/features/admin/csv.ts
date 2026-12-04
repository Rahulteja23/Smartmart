// Prefix spreadsheet formula-like strings, including leading whitespace and control characters.
function isFormulaRisk(s:string):boolean{if(s[0]==='\t'||s[0]==='\r'||s[0]==='\n')return true;for(const ch of s){if(ch.charCodeAt(0)<=31||/\s/.test(ch))continue;return '=+-@'.includes(ch);}return false;}
export function csvCell(value:unknown):string{let s=value===null||value===undefined?'':typeof value==='object'?JSON.stringify(value):String(value);if(typeof value!=='number'&&isFormulaRisk(s))s="'"+s;return '"'+s.replaceAll('"','""')+'"';}
export function csvRows(rows:Record<string,unknown>[],columns:string[]):string{return [columns.map(csvCell).join(','),...rows.map(r=>columns.map(c=>csvCell(r[c])).join(','))].join('\r\n');}
