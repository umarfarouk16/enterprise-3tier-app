import { useState, useEffect } from 'react';
import { Activity, Server, Database, Layers, RefreshCw, CheckCircle, XCircle } from 'lucide-react';
import api from '../utils/api';

function HealthDot({ status }) {
  return status === 'healthy'
    ? <CheckCircle className="w-4 h-4 text-emerald-400" />
    : <XCircle className="w-4 h-4 text-red-400" />;
}

export default function SystemHealth() {
  const [health, setHealth] = useState(null);
  const [sysInfo, setSysInfo] = useState(null);
  const [loading, setLoading] = useState(true);

  const refresh = async () => {
    setLoading(true);
    const [h, s] = await Promise.allSettled([
      api.get('/health', { baseURL: '' }),
      api.get('/metrics/system'),
    ]);
    if (h.status === 'fulfilled') setHealth(h.value.data);
    if (s.status === 'fulfilled') setSysInfo(s.value.data);
    setLoading(false);
  };

  useEffect(() => { refresh(); }, []);

  const mb = (bytes) => `${(bytes / 1024 / 1024).toFixed(1)} MB`;

  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-white">System Health</h1>
          <p className="text-slate-500 text-sm">Real-time AWS infrastructure status</p>
        </div>
        <button onClick={refresh} disabled={loading} className="btn-ghost flex items-center gap-2">
          <RefreshCw className={`w-4 h-4 ${loading ? 'animate-spin' : ''}`} /> Refresh
        </button>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
        {/* Overall */}
        <div className="card">
          <div className="flex items-center gap-3 mb-3">
            <Activity className="w-5 h-5 text-blue-400" />
            <h2 className="font-semibold text-slate-200">API Status</h2>
          </div>
          <div className={`text-2xl font-bold mb-1 ${health?.status === 'ok' ? 'text-emerald-400' : 'text-amber-400'}`}>
            {health?.status?.toUpperCase() ?? '—'}
          </div>
          <p className="text-xs text-slate-500">{health?.timestamp ? new Date(health.timestamp).toLocaleTimeString() : 'Loading...'}</p>
        </div>

        {/* DB */}
        <div className="card">
          <div className="flex items-center gap-3 mb-3">
            <Database className="w-5 h-5 text-purple-400" />
            <h2 className="font-semibold text-slate-200">Aurora PostgreSQL</h2>
          </div>
          <div className="flex items-center gap-2 mb-1">
            <HealthDot status={health?.checks?.database} />
            <span className="text-sm capitalize text-slate-300">{health?.checks?.database ?? '—'}</span>
          </div>
          <p className="text-xs text-slate-500">RDS Proxy · Connection Pooling</p>
        </div>

        {/* Redis */}
        <div className="card">
          <div className="flex items-center gap-3 mb-3">
            <Layers className="w-5 h-5 text-amber-400" />
            <h2 className="font-semibold text-slate-200">ElastiCache Redis</h2>
          </div>
          <div className="flex items-center gap-2 mb-1">
            <HealthDot status={health?.checks?.cache} />
            <span className="text-sm capitalize text-slate-300">{health?.checks?.cache ?? '—'}</span>
          </div>
          <p className="text-xs text-slate-500">Auto-scaled shards · Read replicas</p>
        </div>
      </div>

      {/* Instance info */}
      {sysInfo && (
        <div className="card">
          <div className="flex items-center gap-3 mb-4">
            <Server className="w-5 h-5 text-blue-400" />
            <h2 className="font-semibold text-slate-200">App Tier Instance</h2>
          </div>
          <div className="grid grid-cols-2 md:grid-cols-4 gap-4">
            {[
              { label: 'Instance ID', value: sysInfo.instanceId },
              { label: 'Availability Zone', value: sysInfo.az },
              { label: 'Region', value: sysInfo.region },
              { label: 'Tier', value: sysInfo.tier },
              { label: 'Uptime', value: `${Math.floor(sysInfo.uptime / 60)}m ${Math.floor(sysInfo.uptime % 60)}s` },
              { label: 'RSS Memory', value: mb(sysInfo.memory.rss) },
              { label: 'Heap Used', value: mb(sysInfo.memory.heapUsed) },
              { label: 'Node.js', value: sysInfo.nodeVersion },
            ].map(({ label, value }) => (
              <div key={label} className="bg-slate-800/50 rounded-lg p-3">
                <p className="text-xs text-slate-500 mb-1">{label}</p>
                <p className="text-sm font-mono text-slate-200 truncate">{value}</p>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Architecture overview */}
      <div className="card">
        <h2 className="font-semibold text-slate-200 mb-4">AWS Architecture</h2>
        <div className="grid grid-cols-1 md:grid-cols-3 gap-4 text-sm">
          {[
            {
              tier: 'Web Tier · Public Subnets',
              color: 'border-blue-800 bg-blue-900/10',
              items: ['Public ALB (multi-AZ, TLS)', 'EC2 Auto Scaling Group', 'Min 3 instances · CPU 60% target', 'CloudFront + WAF + Shield'],
            },
            {
              tier: 'App Tier · Private Subnets',
              color: 'border-purple-800 bg-purple-900/10',
              items: ['Internal ALB (private only)', 'ASG / EKS · Min 3', 'Node.js Express API', 'X-Ray tracing · CloudWatch'],
            },
            {
              tier: 'Data Tier · Isolated Subnets',
              color: 'border-emerald-800 bg-emerald-900/10',
              items: ['Aurora PostgreSQL cluster', 'RDS Proxy connection pooling', 'ElastiCache Redis (auto-sharded)', 'AWS Backup + KMS encryption'],
            },
          ].map(({ tier, color, items }) => (
            <div key={tier} className={`border rounded-lg p-4 ${color}`}>
              <h3 className="font-medium text-slate-300 mb-3 text-xs uppercase tracking-wider">{tier}</h3>
              <ul className="space-y-1.5">
                {items.map((item) => (
                  <li key={item} className="flex items-center gap-2 text-slate-400 text-xs">
                    <div className="w-1 h-1 rounded-full bg-slate-500 flex-shrink-0" />
                    {item}
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
