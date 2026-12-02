import React from 'react';
import { cleanup,render,screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { QueryClient,QueryClientProvider } from '@tanstack/react-query';
import { afterEach,describe,expect,it,vi } from 'vitest';
vi.mock('../src/lib/supabase',()=>({supabase:null,isSupabaseConfigured:false}));
vi.mock('../src/services/storefront',async(importOriginal)=>{const original=await importOriginal<typeof import('../src/services/storefront')>();return {...original,catalog:vi.fn(),categories:vi.fn(),brands:vi.fn()};});
import { AuthProvider } from '../src/features/auth-context';
import { Shop } from '../src/pages/customer/shop';
import * as api from '../src/services/storefront';
import type { CatalogItem } from '../src/types/storefront';
const fixture:CatalogItem={variant_id:'00000000-0000-4000-8000-000000000001',product_id:'00000000-0000-4000-8000-000000000002',slug:'fixture-rice',name:'Test fixture rice',description:null,category_name:'Fixture category',category_slug:'fixture-category',brand_name:null,variant_name:'1 kg',unit:'kg',mrp_minor:10000,selling_price_minor:8000,available_quantity:2,image_path:null,image_alt:null,total_count:1};
function open(url='/shop'){const client=new QueryClient({defaultOptions:{queries:{retry:false,gcTime:0}}});return render(<MemoryRouter initialEntries={[url]}><QueryClientProvider client={client}><AuthProvider><Shop/></AuthProvider></QueryClientProvider></MemoryRouter>);}
afterEach(()=>{cleanup();vi.resetAllMocks();});
describe('Catalog presentation (mocked service responses only, not live integration)',()=>{
 it('displays a returned product and passes query filters to the service',async()=>{vi.mocked(api.catalog).mockResolvedValue([fixture]);vi.mocked(api.categories).mockResolvedValue([]);vi.mocked(api.brands).mockResolvedValue([]);open('/shop?q=rice&min=50&stock=1&sort=price_asc');expect(await screen.findByText('Test fixture rice')).toBeTruthy();expect(screen.getByText('In stock')).toBeTruthy();expect(api.catalog).toHaveBeenCalledWith(expect.objectContaining({query:'rice',min:5000,inStock:true,sort:'price_asc'}));});
 it('renders an empty result without inserting demo products',async()=>{vi.mocked(api.catalog).mockResolvedValue([]);vi.mocked(api.categories).mockResolvedValue([]);vi.mocked(api.brands).mockResolvedValue([]);open();expect(await screen.findByText(/No groceries match your filters/)).toBeTruthy();expect(screen.queryByText(fixture.name)).toBeNull();});
 it('distinguishes a failed request from empty data',async()=>{vi.mocked(api.catalog).mockRejectedValue(new Error('Fixture network failure'));vi.mocked(api.categories).mockResolvedValue([]);vi.mocked(api.brands).mockResolvedValue([]);open();expect(await screen.findByText('Fixture network failure')).toBeTruthy();expect(screen.queryByText(/No groceries match your filters/)).toBeNull();});
});
