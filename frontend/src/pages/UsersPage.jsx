import { useState, useEffect } from 'react';
import { Users, Loader2 } from 'lucide-react';
import api from '../utils/api';

const ROLE_BADGE = {
  admin: 'bg-red-900/40 text-red-400',
  manager: 'bg-blue-900/40 text-blue-400',
  viewer: 'bg-slate-800 text-slate-400',
};

export default function UsersPage() {
  const [data, setData] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  useEffect(() => {
    api.get('/users')
      .then((r) => setData(r.data.data))
      .catch((e) => setError(e.response?.data?.error || 'Failed to load users'))
      .finally(() => setLoading(false));
  }, []);

  if (loading) return <div className="flex items-center justify-center h-64"><Loader2 className="w-6 h-6 animate-spin text-blue-500" /></div>;
  if (error) return <div className="card text-center py-10 text-red-400">{error}</div>;

  return (
    <div className="space-y-5">
      <div>
        <h1 className="text-2xl font-bold text-white">Users</h1>
        <p className="text-slate-500 text-sm">{data.length} team members</p>
      </div>

      <div className="card overflow-hidden p-0">
        {data.length === 0 ? (
          <div className="flex flex-col items-center justify-center h-48 text-slate-600">
            <Users className="w-8 h-8 mb-2" />
            <p>No users found</p>
          </div>
        ) : (
          <table className="w-full text-sm">
            <thead className="bg-slate-800/50">
              <tr>
                {['User', 'Email', 'Role', 'Department', 'Last Login', 'Status'].map((h) => (
                  <th key={h} className="text-left text-xs font-medium text-slate-500 px-4 py-3">{h}</th>
                ))}
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/50">
              {data.map((u) => (
                <tr key={u.id} className="hover:bg-slate-800/30 transition-colors">
                  <td className="px-4 py-3">
                    <div className="flex items-center gap-3">
                      <div className="w-8 h-8 rounded-full bg-blue-600/80 flex items-center justify-center text-xs font-bold text-white flex-shrink-0">
                        {u.name[0]}
                      </div>
                      <span className="text-slate-200 font-medium">{u.name}</span>
                    </div>
                  </td>
                  <td className="px-4 py-3 text-slate-400 text-xs">{u.email}</td>
                  <td className="px-4 py-3">
                    <span className={`badge capitalize ${ROLE_BADGE[u.role]}`}>{u.role}</span>
                  </td>
                  <td className="px-4 py-3 text-slate-400">{u.department ?? '—'}</td>
                  <td className="px-4 py-3 text-slate-500 text-xs">
                    {u.lastLogin ? new Date(u.lastLogin).toLocaleDateString() : 'Never'}
                  </td>
                  <td className="px-4 py-3">
                    <span className={`badge ${u.isActive ? 'bg-emerald-900/40 text-emerald-400' : 'bg-slate-800 text-slate-500'}`}>
                      {u.isActive ? 'Active' : 'Inactive'}
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </div>
  );
}
