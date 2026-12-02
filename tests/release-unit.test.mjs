import test from 'node:test';import assert from 'node:assert/strict';import {boundedBody,BodyLimitError} from '../supabase/functions/_shared/bounded-body.ts';
const request=body=>new Request('http://localhost',{method:'POST',body,duplex:'half'});
test('preserves original bytes for HMAC',async()=>{const bytes=new Uint8Array([0,255,10,13]);assert.deepEqual(await boundedBody(request(bytes),4),bytes);});
test('rejects byte length, including multi-byte text',async()=>{await assert.rejects(boundedBody(request('తెలుగు'),5),BodyLimitError);});
test('rejects oversized chunked stream',async()=>{const stream=new ReadableStream({start(c){c.enqueue(new Uint8Array(3));c.enqueue(new Uint8Array(3));c.close();}});await assert.rejects(boundedBody(request(stream),5),BodyLimitError);});
test('accepts exact boundary and empty requests',async()=>{assert.equal((await boundedBody(request('abcd'),4)).length,4);assert.equal((await boundedBody(new Request('http://localhost'),4)).length,0);});
test('rejects declared oversized content before reading',async()=>{await assert.rejects(boundedBody(new Request('http://localhost',{method:'POST',headers:{'content-length':'99999'},body:'x'}),10),BodyLimitError);});
