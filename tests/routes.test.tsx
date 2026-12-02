import React from 'react';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MemoryRouter } from 'react-router-dom';
import { AuthProvider } from '../src/features/auth-context';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
vi.mock('../src/lib/supabase',()=>({supabase:null,isSupabaseConfigured:false}));
import { App } from '../src/app/app';
afterEach(cleanup);
function open(path: string) { render(<MemoryRouter initialEntries={[path]}><QueryClientProvider client={new QueryClient({defaultOptions:{queries:{retry:false}}})}><AuthProvider><App/></AuthProvider></QueryClientProvider></MemoryRouter>); }
describe('Storefront and protected routes', () => {
  it('shows the storefront', () => { open('/'); expect(screen.getByRole('heading',{name:/your everyday essentials/i})).toBeTruthy(); });
  it('does not fabricate products', async () => { open('/shop'); expect(await screen.findAllByText('Store connection is not configured.')).not.toHaveLength(0); });
  it.each(['/employee/dashboard','/admin/products','/account/orders'])('keeps %s unavailable', (path) => { open(path); expect(screen.getByRole('heading',{name:'Access unavailable'})).toBeTruthy(); });
  it('handles unknown public paths', () => {open('/not-a-real-page'); expect(screen.getByRole('heading',{name:'Page not found'})).toBeTruthy();});
});
