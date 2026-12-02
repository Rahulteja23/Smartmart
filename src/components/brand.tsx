import { ShoppingBasket } from 'lucide-react';
import { Link } from 'react-router-dom';
export function Brand() { return <Link to="/" className="inline-flex items-center gap-2 font-bold text-xl tracking-tight"><span className="rounded-xl bg-primary p-2 text-white"><ShoppingBasket size={22} aria-hidden="true"/></span> SmartMart<span className="sr-only"> home</span></Link>; }
