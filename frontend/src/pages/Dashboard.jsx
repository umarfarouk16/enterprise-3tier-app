import { useState, useEffect } from 'react';
import { DollarSign, ShoppingCart, Package, Users, AlertTriangle, Loader2 } from 'lucide-react';
import {
  AreaChart, Area, XAxis, YAxis, CartesianGrid, Tooltip,
  ResponsiveContainer, PieChart, Pie, Cell, Legend
} from 'recharts';
import StatCard from '../components/StatCard';
import api from '../utils/api';

const STATUS_COLORS = {
  pending: '#f59e0b',
  processing: '#3b82f6',
  shipped: '#8b5cf6',
  delivered: '#10b981',
  cancelled: '#ef4444',
};

export default function Dashboard() {
  const [metrics, setMetrics] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  useEffect(() => {
    api.get('/metrics/dashboard')
      .then((r) => setMetrics(r.data))
      .catch(() => setError('Failed to load metrics'))
      .finally(() => setLoading(false));
  }, []);

  if (loading) return (
    <div className="flex items-center justify-center h-64">
      <Loader2 className="w-8 h-8 animate-spin text-blue-500" />
    </div>
  );

  if (error) return (
    <div className="card text-center py-10 text-red-400">{error}</div>
  );

  const { kpis, ordersByStatus = [], revenueByDay = [], topProducts = [] } = metrics;

  const pieData = ordersByStatus.map((o) => ({
    name: o.status,
    value: parseInt(o.count),
    color: STATUS_COLORS[o.status] || '#64748b',
  }));

  const areaData = revenueByDay.map((d) => ({
    date: new Date(d.date).toLocaleDateString('en-US', { month: 'short', day: 'numeric' }),
    Revenue: parseFloat(d.revenue || 0),
    Orders: parseInt(d.orders || 0),
  }));

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold text-white">Dashboard</h1>
        <p className="text-slate-500 text-sm mt-0.5">
          Enterprise 3-tier app · Aurora + ElastiCache ·{' '}
          {metrics.cached ? (
            <span className="text-emerald-400">Served from Redis cache</span>
          ) : (
            <span className="text-blue-400">Live from Aurora</span>
          )}
        </p>
      </div>

      {/* KPI Grid */}
      <div className="grid grid-cols-2 xl:grid-cols-4 gap-4">
        <StatCard
          title="Total Revenue"
          value={`$${Number(kpis.totalRevenue).toLocaleString()}`}
          subtitle={`$${Number(kpis.revenueThisMonth).toLocaleString()} this month`}
          icon={DollarSign}
          iconColor="green"
          trend={12}
        />
        <StatCard
          title="Total Orders"
          value={kpis.totalOrders.toLocaleString()}
          subtitle={`${kpis.ordersThisWeek} this week`}
          icon={ShoppingCart}
          iconColor="blue"
          trend={8}
        />
        <StatCard
          title="Active Products"
          value={kpis.totalProducts.toLocaleString()}
          subtitle={
            kpis.lowStockProducts > 0
              ? `⚠ ${kpis.lowStockProducts} low stock`
              : 'All well stocked'
          }
          icon={Package}
          iconColor={kpis.lowStockProducts > 0 ? 'amber' : 'purple'}
        />
        <StatCard
          title="Users"
          value={kpis.totalUsers.toLocaleString()}
          subtitle={`${kpis.activeUsers} active this week`}
          icon={Users}
          iconColor="purple"
        />
      </div>

      {/* Charts */}
      <div className="grid grid-cols-1 xl:grid-cols-3 gap-6">
        {/* Revenue Chart */}
        <div className="card xl:col-span-2">
          <h2 className="text-sm font-semibold text-slate-300 mb-4">Revenue (30 days)</h2>
          {areaData.length === 0 ? (
            <div className="h-48 flex items-center justify-center text-slate-600">No data yet</div>
          ) : (
            <ResponsiveContainer width="100%" height={220}>
              <AreaChart data={areaData}>
                <defs>
                  <linearGradient id="rev" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="5%" stopColor="#3b82f6" stopOpacity={0.3} />
                    <stop offset="95%" stopColor="#3b82f6" stopOpacity={0} />
                  </linearGradient>
                </defs>
                <CartesianGrid strokeDasharray="3 3" stroke="#1e293b" />
                <XAxis dataKey="date" tick={{ fontSize: 11, fill: '#64748b' }} tickLine={false} axisLine={false} />
                <YAxis tick={{ fontSize: 11, fill: '#64748b' }} tickLine={false} axisLine={false} tickFormatter={(v) => `$${(v/1000).toFixed(0)}k`} />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid #1e293b', borderRadius: 8, fontSize: 12 }}
                  labelStyle={{ color: '#94a3b8' }}
                  formatter={(v) => [`$${v.toLocaleString()}`, 'Revenue']}
                />
                <Area type="monotone" dataKey="Revenue" stroke="#3b82f6" fill="url(#rev)" strokeWidth={2} dot={false} />
              </AreaChart>
            </ResponsiveContainer>
          )}
        </div>

        {/* Order Status Pie */}
        <div className="card">
          <h2 className="text-sm font-semibold text-slate-300 mb-4">Orders by Status</h2>
          {pieData.length === 0 ? (
            <div className="h-48 flex items-center justify-center text-slate-600">No orders yet</div>
          ) : (
            <ResponsiveContainer width="100%" height={220}>
              <PieChart>
                <Pie data={pieData} cx="50%" cy="45%" innerRadius={55} outerRadius={80} paddingAngle={3} dataKey="value">
                  {pieData.map((entry, i) => <Cell key={i} fill={entry.color} />)}
                </Pie>
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid #1e293b', borderRadius: 8, fontSize: 12 }}
                  formatter={(v, _, { payload }) => [v, payload.name]}
                />
                <Legend iconType="circle" iconSize={8} formatter={(val) => <span className="text-xs text-slate-400 capitalize">{val}</span>} />
              </PieChart>
            </ResponsiveContainer>
          )}
        </div>
      </div>

      {/* Low Stock Alert + Top Products */}
      <div className="card">
        <h2 className="text-sm font-semibold text-slate-300 mb-4 flex items-center gap-2">
          <AlertTriangle className="w-4 h-4 text-amber-400" /> Low Stock Products
        </h2>
        {topProducts.length === 0 ? (
          <p className="text-slate-600 text-sm">All products well stocked</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="border-b border-slate-800">
                  {['SKU', 'Product', 'Category', 'Stock', 'Price'].map((h) => (
                    <th key={h} className="text-left text-xs font-medium text-slate-500 pb-2 pr-4">{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/50">
                {topProducts.map((p) => (
                  <tr key={p.id} className="hover:bg-slate-800/30 transition-colors">
                    <td className="py-2.5 pr-4 font-mono text-xs text-slate-400">{p.sku}</td>
                    <td className="py-2.5 pr-4 text-slate-200">{p.name}</td>
                    <td className="py-2.5 pr-4">
                      <span className="badge bg-slate-800 text-slate-400">{p.category}</span>
                    </td>
                    <td className="py-2.5 pr-4">
                      <span className={`badge ${p.stock <= 10 ? 'bg-red-900/40 text-red-400' : 'bg-amber-900/40 text-amber-400'}`}>
                        {p.stock} units
                      </span>
                    </td>
                    <td className="py-2.5 text-slate-300">${Number(p.price).toLocaleString()}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
}
