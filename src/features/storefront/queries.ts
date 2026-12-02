import { useQuery,useMutation,useQueryClient } from '@tanstack/react-query';
import { useAuth } from '@/features/auth-context';
import * as api from '@/services/storefront';
import type { CatalogFilters } from '@/types/storefront';
export function useCustomerId(){const auth=useAuth();return auth.state==='ready'&&auth.access?.portal==='customer'?auth.access.userId:undefined;}
export function useCatalog(f:CatalogFilters={}){return useQuery({queryKey:['catalog',f],queryFn:()=>api.catalog(f)});}
export function useCategories(){return useQuery({queryKey:['categories'],queryFn:api.categories});}
export function useBrands(){return useQuery({queryKey:['brands'],queryFn:api.brands});}
export function useCart(){const user=useCustomerId();return useQuery({queryKey:['customer',user,'cart'],queryFn:()=>api.cart(user!),enabled:!!user,staleTime:0});}
export function useWishlist(){const user=useCustomerId();return useQuery({queryKey:['customer',user,'wishlist'],queryFn:()=>api.wishlist(user!),enabled:!!user,staleTime:0});}
export function useCartChange(){const user=useCustomerId();const cache=useQueryClient();return useMutation({mutationFn:({variant,quantity,mode}:{variant:string;quantity:number;mode:'add'|'set'})=>{if(!user)throw new Error('Sign in as a customer.');return api.changeCart(variant,quantity,mode);},onSettled:()=>cache.invalidateQueries({queryKey:['customer',user,'cart']})});}
export function useWishlistChange(){const user=useCustomerId();const cache=useQueryClient();return useMutation({mutationFn:({variant,saved}:{variant:string;saved:boolean})=>{if(!user)throw new Error('Sign in as a customer.');return api.setWishlist(variant,saved);},onSettled:()=>cache.invalidateQueries({queryKey:['customer',user,'wishlist']})});}
