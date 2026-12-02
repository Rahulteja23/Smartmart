import {LanguageProvider} from '@/features/advanced/language';
import { AuthProvider,useAuth } from '@/features/auth-context';
import { QueryClient, QueryClientProvider, useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, type PropsWithChildren } from 'react';
const queryClient = new QueryClient({defaultOptions: {queries: {retry: 1, staleTime: 30_000}}});
function CustomerCacheBoundary({children}:PropsWithChildren){const auth=useAuth();const cache=useQueryClient();const previous=useRef<string|undefined>(undefined);const id=auth.session?.user.id;useEffect(()=>{const old=previous.current;previous.current=id;if(old&&old!==id){for(const scope of ['customer','employee','admin'])void cache.cancelQueries({queryKey:[scope,old]}).finally(()=>cache.removeQueries({queryKey:[scope,old]}));}},[id,cache]);return <>{children}</>;}
export function Providers({children}: PropsWithChildren) { return <QueryClientProvider client={queryClient}><AuthProvider><CustomerCacheBoundary><LanguageProvider>{children}</LanguageProvider></CustomerCacheBoundary></AuthProvider></QueryClientProvider>; }
