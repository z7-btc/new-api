/*
Copyright (C) 2023-2026 QuantumNous

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as
published by the Free Software Foundation, either version 3 of the
License, or (at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
GNU Affero General Public License for more details.

You should have received a copy of the GNU Affero General Public License
along with this program. If not, see <https://www.gnu.org/licenses/>.

For commercial licensing, please contact support@quantumnous.com
*/
import { Share2 } from 'lucide-react'
import { useTranslation } from 'react-i18next'

import { CopyButton } from '@/components/copy-button'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { IconBadge } from '@/components/ui/icon-badge'
import { Input } from '@/components/ui/input'
import { Skeleton } from '@/components/ui/skeleton'
import { formatCurrencyUSD, formatNumber, formatQuota } from '@/lib/format'

import type { AffiliateInfo, UserWalletData } from '../types'

interface AffiliateRewardsCardProps {
  user: UserWalletData | null
  affiliateLink: string
  onTransfer: () => void
  complianceConfirmed?: boolean
  loading?: boolean
  info?: AffiliateInfo | null
}

export function AffiliateRewardsCard({
  user,
  affiliateLink,
  onTransfer,
  complianceConfirmed = true,
  loading,
  info,
}: AffiliateRewardsCardProps) {
  const { t } = useTranslation()
  if (loading) {
    return (
      <Card data-card-hover='false' className='bg-muted/20 py-0'>
        <CardContent className='grid gap-4 p-3 sm:p-4 lg:grid-cols-[minmax(220px,1fr)_minmax(220px,0.72fr)_minmax(320px,1.15fr)] lg:items-center'>
          <div>
            <Skeleton className='h-5 w-32' />
            <Skeleton className='mt-2 h-4 w-48' />
          </div>
          <Skeleton className='h-14 rounded-lg' />
          <Skeleton className='h-10 rounded-lg' />
        </CardContent>
      </Card>
    )
  }

  const hasRewards = (user?.aff_quota ?? 0) > 0
  const ratePercent = info ? Math.round(info.rate_bps / 100) : 0
  const nextRatePercent = info ? Math.round(info.next_rate_bps / 100) : 0
  const remainingMoney =
    info && info.next_threshold_money > 0
      ? Math.max(info.next_threshold_money - info.team_topup_money, 0)
      : 0

  return (
    <Card data-card-hover='false' className='bg-muted/20 py-0'>
      <CardContent className='grid gap-3 p-3 sm:gap-4 sm:p-4 lg:grid-cols-[minmax(200px,1fr)_minmax(180px,0.65fr)_minmax(280px,1fr)] lg:items-center'>
        <div className='flex min-w-0 items-center gap-2.5'>
          <IconBadge tone='chart-3'>
            <Share2 />
          </IconBadge>
          <div className='min-w-0'>
            <div className='flex items-center gap-2'>
              <h3 className='truncate text-sm font-semibold'>
                {t('Referral Program')}
              </h3>
              {info ? (
                <span className='bg-primary/10 text-primary shrink-0 rounded-full px-2 py-0.5 text-[10px] font-semibold'>
                  {t('Current commission: {{rate}}%', { rate: ratePercent })}
                </span>
              ) : null}
            </div>
            <p className='text-muted-foreground line-clamp-2 text-xs'>
              {info
                ? t(
                    'Earn {{rate}}% of every friend top-up, credited straight to your balance.',
                    { rate: ratePercent }
                  )
                : t(
                    'Earn rewards when users join through your referral link. Transfer accumulated rewards to your balance anytime.'
                  )}
            </p>
          </div>
        </div>

        <div className='grid grid-cols-3 gap-1.5 text-center'>
          {[
            [
              t('Total Commission'),
              info ? formatQuota(info.commission_quota) : '-',
            ],
            [
              t('Team Top-ups'),
              info ? formatCurrencyUSD(info.team_topup_money) : '-',
            ],
            [t('Invites'), String(info?.invite_count ?? user?.aff_count ?? 0)],
          ].map(([label, value]) => (
            <div key={label}>
              <div className='text-muted-foreground truncate text-[10px] font-medium tracking-wider uppercase'>
                {label}
              </div>
              <div className='mt-0.5 truncate text-sm font-semibold tabular-nums'>
                {value}
              </div>
            </div>
          ))}
        </div>

        <div className='flex items-center gap-2'>
          <Input
            value={affiliateLink}
            readOnly
            className='border-muted bg-background/70 h-9 min-w-0 flex-1 font-mono text-xs'
          />
          <CopyButton
            value={affiliateLink}
            variant='outline'
            className='bg-background size-9 shrink-0'
            iconClassName='size-4'
            tooltip={t('Copy referral link')}
            aria-label={t('Copy referral link')}
          />
          {hasRewards && (
            <Button
              onClick={onTransfer}
              disabled={!complianceConfirmed}
              className='h-9 shrink-0 px-3'
              size='sm'
            >
              {t('Transfer to Balance')}
            </Button>
          )}
        </div>

        {info ? (
          <div className='text-muted-foreground space-y-1 border-t pt-2.5 text-xs lg:col-span-3'>
            <p>
              {t(
                'How it works: friends who sign up through your link earn you {{rate}}% of each top-up they make, paid straight into your balance. Their cumulative top-ups of $100 unlock 10%, and $500 unlock 15%.',
                { rate: ratePercent }
              )}
            </p>
            <p className='text-foreground/80 font-medium'>
              {info.next_threshold_money > 0
                ? t(
                    'Friends have topped up ${{current}} in total. ${{remaining}} more to unlock {{rate}}%.',
                    {
                      current: formatNumber(info.team_topup_money),
                      remaining: formatNumber(remainingMoney),
                      rate: nextRatePercent,
                    }
                  )
                : t(
                    "Friends have topped up ${{current}} in total. You're on the top tier of {{rate}}%.",
                    {
                      current: formatNumber(info.team_topup_money),
                      rate: ratePercent,
                    }
                  )}
            </p>
          </div>
        ) : null}

        {!complianceConfirmed ? (
          <p className='text-muted-foreground text-xs lg:col-span-3'>
            {t(
              'Referral reward transfer is disabled until the administrator confirms compliance terms.'
            )}
          </p>
        ) : null}
      </CardContent>
    </Card>
  )
}
