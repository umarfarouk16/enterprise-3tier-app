import { useState, useEffect } from 'react';
import { ShoppingCart, Loader2, ChevronLeft, ChevronRight } from 'lucide-react';
import api from '../utils/api';

const STATUS_BADGE = {
  pending: 'bg-amber-900/40 text-amber-400',
  processing: 'bg-blue-900/40 text-blue-400',
  shipped: 'bg-purple-900/40 text-purple-400',
  delivered: 'bg-emerald-900/40 text-emerald-400',
  cancelled: 'bg-red-900/40 text-red-400',
};

export default function Orders() {
  const [data, setData] = useState({ data: [], pagination: {} });
  const [loading, setLoading] = useState(true);
  const [status, setStatus] = useState('');
  const [page, setPage] = useState(1);

  useEffect(() => {
    setLoading(true);
    const params = { page, limit: 15 };
    if (status) params.status = status;
    api.get('/orders', { params })
      .then((r) => setData(r.data))
      .catch(() => {})
      .finally(() => setLoading(false));
  }, [page, status]);

  const statuses = ['pending', 'processing', 'shipped', 'delivered', 'cancelled'];

  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-white">Orders</h1>
          <p className="text-slate-500 text-sm">{data.pagination.total ?? '—'} total orders</p>
        </div>
        <select
          value={status}
          onChange={(e) => { setStatus(e.target.value); setPage(1); }}
          className="bg-slate-900 border border-slate-800 rounded-lg px-3 py-2 text-sm text-slate-300 focus:outline-none focus:border-blue-500"
        >
          <option value="">All Statuses</option>
          {statuses.map((s) => <option key={s} className="capitalize">{s}</option>)}
        </select>
      </div>

      <div className="card overflow-hidden p-0">
        {loading ? (
          <div className="flex items-center justify-center h-48">
            <Loader2 className="w-6 h-6 animate-spin text-blue-500" />
          </div>
        ) : data.data.length === 0 ? (
          <div className="flex flex-col items-center justify-center h-48 text-slate-600">
            <ShoppingCart className="w-8 h-8 mb-2" />
            <p>No orders found</p>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead className="bg-slate-800/50">
                <tr>
                  {['Order #', 'Customer', 'Amount', 'Items', 'Status', 'Date'].map((h) => (
                    <th key={h} className="text-left text-xs font-medium text-slate-500 px-4 py-3">{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/50">
                {data.data.map((o) => (
                  <tr key={o.id} className="hover:bg-slate-800/30 transition-colors">
                    <td className="px-4 py-3 font-mono text-xs text-blue-400">{o.orderNumber}</td>
                    <td className="px-4 py-3 text-slate-300">{o.User?.name ?? '—'}</td>
                    <td className="px-4 py-3 font-medium text-white">
                      {o.currency} ${Number(o.totalAmount).toLocaleString()}
                    </td>
                    <td className="px-4 py-3 text-slate-400">{o.items?.length ?? 0}</td>
                    <td className="px-4 py-3">
                      <span className={`badge capitalize ${STATUS_BADGE[o.status]}`}>{o.status}</span>
                    </td>
                    <td className="px-4 py-3 text-slate-500 text-xs">
                      {new Date(o.createdAt).toLocaleDateString()}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        {data.pagination.pages > 1 && (
          <div className="flex items-center justify-between px-4 py-3 border-t border-slate-800">
            <span className="text-xs text-slate-500">Page {page} of {data.pagination.pages}</span>
            <div className="flex gap-2">
              <button onClick={() => setPage((p) => Math.max(1, p - 1))} disabled={page === 1} className="btn-ghost p-1.5 disabled:opacity-30">
                <ChevronLeft className="w-4 h-4" />
              </button>
              <button onClick={() => setPage((p) => Math.min(data.pagination.pages, p + 1))} disabled={page === data.pagination.pages} className="btn-ghost p-1.5 disabled:opacity-30">
                <ChevronRight className="w-4 h-4" />
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
