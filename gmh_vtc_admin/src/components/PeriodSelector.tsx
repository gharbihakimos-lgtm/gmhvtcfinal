import React from 'react';

export type Period = 'today' | 'week' | 'month' | 'year' | 'all';

interface PeriodSelectorProps {
  value: Period;
  onChange: (period: Period) => void;
}

const periods: { key: Period; label: string }[] = [
  { key: 'today', label: "Aujourd'hui" },
  { key: 'week', label: 'Semaine' },
  { key: 'month', label: 'Mois' },
  { key: 'year', label: 'Année' },
  { key: 'all', label: 'Tout' },
];

export const PeriodSelector: React.FC<PeriodSelectorProps> = ({ value, onChange }) => {
  return (
    <div
      style={{
        display: 'inline-flex',
        gap: '4px',
        padding: '4px',
        borderRadius: '12px',
        backgroundColor: 'rgba(255, 255, 255, 0.04)',
        border: '1px solid rgba(255, 255, 255, 0.08)',
      }}
    >
      {periods.map((p) => (
        <button
          key={p.key}
          onClick={() => onChange(p.key)}
          style={{
            padding: '8px 16px',
            borderRadius: '8px',
            border: 'none',
            cursor: 'pointer',
            fontSize: '0.8125rem',
            fontWeight: value === p.key ? '600' : '400',
            color: value === p.key ? '#fff' : 'var(--text-secondary)',
            backgroundColor: value === p.key ? 'var(--primary-color)' : 'transparent',
            transition: 'all 0.2s ease',
            boxShadow: value === p.key ? '0 2px 8px rgba(59, 130, 246, 0.3)' : 'none',
          }}
        >
          {p.label}
        </button>
      ))}
    </div>
  );
};
