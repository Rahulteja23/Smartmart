// Prefix spreadsheet formula-like strings, including leading whitespace and control characters.
export function csvCell(value:unknown):string{let s=value===null||value===undefined?'':typeof value==='object'?JSON.stringify(value):String(value);if(typeof value!=='number'&&/^[\s\u0000-\u001f]*[=+\-@]|^[\t\r\n]/.test(s))s="'"+s;return '"'+s.replaceAll('"','""')+'"';}
export function csvRows(rows:Record<string,unknown>[],columns:string[]):string{return [columns.map(csvCell).join(','),...rows.map(r=>columns.map(c=>csvCell(r[c])).join(','))].join('\r\n');}
