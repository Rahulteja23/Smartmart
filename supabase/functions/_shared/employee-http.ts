import {admin,customer,json,rpc,serve,uuid,HttpError} from './http.ts';
import {validEmployeeInput,employeeCommands} from './employee-input.ts';
export function serveEmployee(allowed:readonly string[]=employeeCommands){serve(async req=>{const actor=await customer(req);const body=await json(req);if(!validEmployeeInput(body.command,body.payload,allowed))throw new HttpError(400,'Invalid staff operation input');return rpc(admin(),'employee_command',{p_actor:actor.id,p_key:uuid(body.key),p_command:body.command,p_payload:body.payload});});}
