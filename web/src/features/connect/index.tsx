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
import { useNavigate } from '@tanstack/react-router'
import {
  Check,
  Copy,
  KeyRound,
  MonitorDown,
  TerminalSquare,
} from 'lucide-react'
import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { toast } from 'sonner'

import { SectionPageLayout } from '@/components/layout'
import {
  Accordion,
  AccordionContent,
  AccordionItem,
  AccordionTrigger,
} from '@/components/ui/accordion'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { TitledCard } from '@/components/ui/titled-card'

type TargetOS = 'windows' | 'unix'
type ClientId = 'claude' | 'codex'

function detectOS(): TargetOS {
  if (typeof navigator === 'undefined') return 'windows'
  return /Windows/i.test(navigator.userAgent) ? 'windows' : 'unix'
}

// Static files live under /connect-files/ so the /connect page route stays
// free for the SPA (a real /connect directory would shadow the page and the
// server would answer refreshes with a file listing instead of index.html).
// The ?v= busts the 7-day Cache-Control the server sets on static assets.
const CONNECT_FILES_VERSION = '20261129'

function scriptURL(origin: string, client: ClientId, os: TargetOS): string {
  const file = `${client}.${os === 'windows' ? 'ps1' : 'sh'}`
  return `${origin}/connect-files/${file}?v=${CONNECT_FILES_VERSION}`
}

function commandFor(origin: string, client: ClientId, os: TargetOS): string {
  const url = scriptURL(origin, client, os)
  return os === 'windows' ? `irm ${url} | iex` : `curl -fsSL ${url} | bash`
}

function CommandBox(props: {
  copyId: string
  command: string
  copied: string | null
  onCopy: (id: string, text: string) => void
}) {
  const { t } = useTranslation()
  const isCopied = props.copied === props.copyId
  return (
    <div className='mt-3 flex items-start gap-2'>
      <code className='bg-muted/60 flex-1 overflow-x-auto rounded-md border px-3 py-2 font-mono text-xs leading-relaxed break-all whitespace-pre-wrap'>
        {props.command}
      </code>
      <Button
        type='button'
        size='sm'
        variant='outline'
        className='shrink-0'
        onClick={() => props.onCopy(props.copyId, props.command)}
        aria-label={t('Copy command')}
      >
        {isCopied ? <Check className='size-3.5' /> : <Copy className='size-3.5' />}
        <span className='ml-1 hidden sm:inline'>
          {isCopied ? t('Copied') : t('Copy')}
        </span>
      </Button>
    </div>
  )
}

function ClientCard(props: {
  title: string
  description: string
  badge?: string
  copyId: string
  command: string
  copied: string | null
  onCopy: (id: string, text: string) => void
}) {
  const { t } = useTranslation()
  return (
    <div className='flex h-full flex-col rounded-lg border bg-card p-4'>
      <div className='flex items-center gap-2'>
        <TerminalSquare className='size-4' />
        <span className='text-sm font-semibold'>{props.title}</span>
        {props.badge && <Badge variant='secondary'>{props.badge}</Badge>}
      </div>
      <p className='text-muted-foreground mt-1 text-xs leading-relaxed'>
        {props.description}
      </p>
      <CommandBox
        copyId={props.copyId}
        command={props.command}
        copied={props.copied}
        onCopy={props.onCopy}
      />
      <p className='text-muted-foreground mt-2 text-[11px] leading-relaxed'>
        {t('The script is safe to re-run. Existing settings are backed up first.')}
      </p>
    </div>
  )
}

export function ConnectGuide() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const [os, setOS] = useState<TargetOS>(detectOS)
  const [copied, setCopied] = useState<string | null>(null)
  const origin =
    typeof window === 'undefined' ? 'https://superai.day' : window.location.origin

  const onCopy = async (id: string, text: string) => {
    try {
      await navigator.clipboard.writeText(text)
      setCopied(id)
      toast.success(t('Copied to clipboard'))
      window.setTimeout(() => setCopied((cur) => (cur === id ? null : cur)), 2000)
    } catch {
      toast.error(t('Copy failed. Select the command and copy it manually.'))
    }
  }

  const claudeCommand = commandFor(origin, 'claude', os)
  const codexCommand = commandFor(origin, 'codex', os)

  const seats = [
    {
      seat: 'opus',
      model: 'claude-opus-5-5',
      note: t('Strongest, for heavy work'),
    },
    {
      seat: 'sonnet',
      model: 'claude-sonnet-5-5',
      note: t('Balanced daily driver (default)'),
    },
    {
      seat: 'haiku',
      model: 'claude-haiku-5-5',
      note: t('Fastest and cheapest, used for background tasks'),
    },
  ]

  const faq: Array<{ q: string; a: string }> = [
    {
      q: t('What if I do not have Node.js installed?'),
      a: t(
        'The script installs a portable Node.js automatically from a mirror that works in mainland China, so no administrator rights are needed for Node. If you already have Node.js, the client install uses your existing npm.'
      ),
    },
    {
      q: t('What exactly does the script change?'),
      a: t(
        'It installs Claude Code or Codex, writes a base URL and your API key into the client config, and maps the model tiers to SuperAI models. It also installs a portable Node.js if you do not have one. Every config file it edits is backed up first; shell profile files only get a few lines appended.'
      ),
    },
    {
      q: t('How do I start using it after the script finishes?'),
      a: t(
        'Open a new terminal window and run claude or codex. The first request will use your SuperAI quota.'
      ),
    },
    {
      q: t('How do I switch models?'),
      a: t(
        'In Claude Code type /model opus, /model sonnet or /model haiku. For a model that is not on a seat, pass the full model name with --model, for example --model claude-fable-5-1.'
      ),
    },
    {
      q: t('Where can I see what I spent?'),
      a: t(
        'Usage and billing live in the console: usage logs show every request, and the wallet page shows the remaining balance.'
      ),
    },
  ]

  return (
    <SectionPageLayout>
      <SectionPageLayout.Title>{t('Connect Guide')}</SectionPageLayout.Title>
      <SectionPageLayout.Content>
        <div className='mx-auto flex w-full max-w-5xl flex-col gap-4 sm:gap-5'>
          <p className='text-muted-foreground text-sm leading-relaxed'>
            {t(
              'In about three minutes, connect SuperAI to the terminal AI client you already use. One command per client — the script does the rest.'
            )}
          </p>

          <TitledCard
            title={t('Step 1 · Create an API key')}
            description={t(
              'Every request needs a key. Create one in the console, then paste it when the script asks for it.'
            )}
            icon={<KeyRound className='size-4' />}
          >
            <Button
              type='button'
              size='sm'
              onClick={() => void navigate({ to: '/keys' })}
            >
              {t('Go to API keys')}
            </Button>
          </TitledCard>

          <TitledCard
            title={t('Step 2 · Pick your system, copy one command')}
            description={t(
              'The command downloads the connector script from this site, detects what is already installed, and sets everything up for you.'
            )}
            icon={<MonitorDown className='size-4' />}
          >
            <Tabs value={os} onValueChange={(v) => setOS(v as TargetOS)}>
              <TabsList>
                <TabsTrigger value='windows'>
                  {t('Windows (PowerShell)')}
                </TabsTrigger>
                <TabsTrigger value='unix'>
                  {t('macOS / Linux (Terminal)')}
                </TabsTrigger>
              </TabsList>
            </Tabs>

            <div className='mt-4 grid gap-3 md:grid-cols-2'>
              <ClientCard
                title='Claude Code'
                description={t(
                  'Three model tiers, switch anytime with /model.'
                )}
                badge={t('Recommended')}
                copyId='claude'
                command={claudeCommand}
                copied={copied}
                onCopy={onCopy}
              />
              <ClientCard
                title='Codex'
                description={t(
                  'OpenAI coding agent, wired to the GPT models on this site.'
                )}
                copyId='codex'
                command={codexCommand}
                copied={copied}
                onCopy={onCopy}
              />
            </div>

            <ul className='text-muted-foreground mt-4 list-disc space-y-1 pl-5 text-xs leading-relaxed'>
              <li>
                {t(
                  'Installs the client if missing — packages come from a mainland-China mirror, so no proxy is needed.'
                )}
              </li>
              <li>
                {t(
                  'Asks for your API key, then writes it into the client config.'
                )}
              </li>
              <li>
                {t(
                  'Maps the model tiers so /model opus, /model sonnet and /model haiku all hit SuperAI models.'
                )}
              </li>
            </ul>
          </TitledCard>

          <TitledCard
            title={t('Which model actually runs?')}
            description={t(
              'Claude Code exposes three seats. Each seat is wired to a SuperAI model below.'
            )}
            icon={<TerminalSquare className='size-4' />}
          >
            <div className='overflow-x-auto'>
              <table className='w-full text-left text-sm'>
                <thead>
                  <tr className='border-b text-xs text-muted-foreground'>
                    <th className='py-2 pr-4 font-medium'>{t('Seat')}</th>
                    <th className='py-2 pr-4 font-medium'>{t('Model')}</th>
                    <th className='py-2 font-medium'>{t('Best for')}</th>
                  </tr>
                </thead>
                <tbody>
                  {seats.map((row) => (
                    <tr key={row.seat} className='border-b last:border-0'>
                      <td className='py-2 pr-4 font-mono text-xs'>{row.seat}</td>
                      <td className='py-2 pr-4 font-mono text-xs'>
                        {row.model}
                      </td>
                      <td className='py-2 text-xs text-muted-foreground'>
                        {row.note}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <div className='mt-3 rounded-md border bg-muted/40 p-3 text-xs leading-relaxed'>
              <p>
                <span className='font-medium'>Codex</span>{' '}
                {t(
                  'defaults to {{main}}, with {{review}} for automatic code review.',
                  { main: 'gpt-6.2-sol', review: 'gpt-6.1-terra' }
                )}
              </p>
              <p className='text-muted-foreground mt-2'>
                {t(
                  'Need another model? Pass it by full name, e.g. --model claude-fable-5-1. Any model listed in the console works.'
                )}
              </p>
            </div>
          </TitledCard>

          <TitledCard title={t('FAQ')}>
            <Accordion type='single' collapsible className='w-full'>
              {faq.map((item, idx) => (
                <AccordionItem key={item.q} value={`faq-${idx}`}>
                  <AccordionTrigger className='text-sm'>
                    {item.q}
                  </AccordionTrigger>
                  <AccordionContent className='text-muted-foreground text-xs leading-relaxed'>
                    {item.a}
                  </AccordionContent>
                </AccordionItem>
              ))}
            </Accordion>
          </TitledCard>
        </div>
      </SectionPageLayout.Content>
    </SectionPageLayout>
  )
}
