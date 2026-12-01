import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get('Authorization');
    if (!authHeader) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        status: 401,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      { global: { headers: { Authorization: authHeader } } },
    );

    const { question } = await req.json();
    if (!question || typeof question !== 'string') {
      return new Response(JSON.stringify({ answer: 'Please enter a question.' }), {
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    // Fetch real database state (RLS enforces active user access)
    const [sitesRes, balRes, entriesRes, linesRes, settingsRes] = await Promise.all([
      supabase.from('sites').select('id, name, status, location'),
      supabase.from('stock_balance').select('*'),
      supabase
        .from('stock_entries')
        .select('entry_date, entry_type, quantity, location, supplier, price, note, sites(name), items(name, unit)')
        .eq('is_deleted', false)
        .order('entry_date', { ascending: false })
        .limit(150),
      supabase
        .from('report_lines')
        .select('report_date, kind, title, sites(name)')
        .order('report_date', { ascending: false })
        .limit(60),
      supabase.from('app_settings').select('key, value'),
    ]);

    const priceSetting = (settingsRes.data ?? []).find((s) => s.key === 'price_enabled');
    const priceEnabled = priceSetting ? priceSetting.value !== false : true;

    const contextPayload = {
      today: new Date().toISOString().slice(0, 10),
      price_enabled: priceEnabled,
      sites: sitesRes.data ?? [],
      live_balances: balRes.data ?? [],
      recent_entries: entriesRes.data ?? [],
      recent_report_lines: linesRes.data ?? [],
    };

    const anthropicKey = Deno.env.get('ANTHROPIC_API_KEY');
    if (!anthropicKey) {
      return new Response(
        JSON.stringify({
          answer:
            'ANTHROPIC_API_KEY is not configured in Supabase Edge Function secrets yet.',
        }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    const aiRes = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: {
        'x-api-key': anthropicKey,
        'anthropic-version': '2023-06-01',
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        model: 'claude-3-5-sonnet-latest',
        max_tokens: 600,
        system:
          'You are the Memon Real Estate Site Inventory Assistant. The user may ask in English or Roman Urdu, but you MUST always reply in clear, concise English. Answer ONLY from the provided JSON database snapshot. Never invent numbers. If data or prices are missing, say so explicitly (e.g., "price not entered" or "no entries found").',
        messages: [
          {
            role: 'user',
            content: `Database Snapshot:\n${JSON.stringify(contextPayload)}\n\nQuestion: ${question}`,
          },
        ],
      }),
    });

    const aiJson = await aiRes.json();
    const answer =
      aiJson?.content?.[0]?.text ?? 'Could not generate an answer from the data.';

    return new Response(JSON.stringify({ answer }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  } catch (err) {
    return new Response(JSON.stringify({ answer: `Error: ${err.message}` }), {
      status: 500,
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }
});
