import * as DialogPrimitive from "@radix-ui/react-dialog";
import { ArrowRight, Check, Eye, Palette, Redo2, Undo2, User } from "lucide-react";
import type { ReactNode } from "react";

/** The stacking tip, shown with the buttons people actually tap: Apply, a tool, undo and redo. */

function ApplyPill({ big = false }: { big?: boolean }) {
  return (
    <span
      className={`flex items-center rounded-full bg-[#3378F5] font-semibold text-white ${big ? "h-9 px-4 text-[14px]" : "h-8 px-3.5 text-[13px]"}`}
    >
      Apply
    </span>
  );
}

function IconBox({
  children,
  round = false,
  onCard = false,
  big = false,
}: {
  children: ReactNode;
  round?: boolean;
  onCard?: boolean;
  big?: boolean;
}) {
  return (
    <span
      className={`flex items-center justify-center ${big ? "size-9" : "size-8"} ${round ? "rounded-full" : "rounded-[10px]"} ${onCard ? "border border-[#D6E3FD] bg-white" : "bg-[#F2F2F4]"}`}
    >
      {children}
    </span>
  );
}

const icon = "size-4 text-[#111]";

function Step({ label, children }: { label: string; children: ReactNode }) {
  return (
    <span className="flex flex-1 flex-col items-center gap-1.5">
      <span className="flex h-8 items-center gap-1">{children}</span>
      <span className="text-center text-[12px] leading-snug text-[#4A4A50]">{label}</span>
    </span>
  );
}

const arrow = (
  <ArrowRight className="mt-2.5 size-3.5 shrink-0 text-[#8AA9E8]" strokeWidth={2.5} aria-hidden />
);

/** The tips-list card. Tapping it opens the full tip. */
export function StackTipCard({ onOpen }: { onOpen: () => void }) {
  return (
    <button
      onClick={onOpen}
      aria-label="Stack Multiple Edits. 1, tap Apply. 2, open another tool. 3, undo or redo from the top bar. Shows how stacking works."
      className="flex w-full flex-col gap-2.5 rounded-[14px] border border-[#D6E3FD] bg-[#F0F5FF] px-3.5 pb-3 pt-3.5 text-left transition active:scale-[0.99]"
    >
      <span className="flex w-full items-center justify-between" aria-hidden>
        <span className="text-[15px] font-semibold">Stack Multiple Edits</span>
        <span className="text-[13px] font-semibold text-[#2A6CE8]">See how ›</span>
      </span>
      <span className="flex w-full items-start gap-1" aria-hidden>
        <Step label="1. Tap Apply">
          <ApplyPill />
        </Step>
        {arrow}
        <Step label="2. Open another tool">
          <IconBox onCard>
            <Palette className={icon} />
          </IconBox>
        </Step>
        {arrow}
        <Step label="3. Undo or redo, top bar">
          <IconBox round onCard>
            <Undo2 className={icon} />
          </IconBox>
          <IconBox round onCard>
            <Redo2 className={icon} />
          </IconBox>
        </Step>
      </span>
    </button>
  );
}

function Row({
  n,
  bold,
  rest,
  children,
}: {
  n: number;
  bold: string;
  rest: string;
  children: ReactNode;
}) {
  return (
    <li className="flex items-center gap-3.5">
      <span className="flex size-7 shrink-0 items-center justify-center rounded-full bg-[#111] text-[14px] font-bold text-white">
        {n}
      </span>
      <span className="flex-1 text-[15px] leading-snug">
        <b className="font-semibold">{bold}</b>
        {rest}
      </span>
      <span className="flex shrink-0 gap-1.5" aria-hidden>
        {children}
      </span>
    </li>
  );
}

function Chip({ text, on = false }: { text: string; on?: boolean }) {
  return (
    <span
      className={`self-start rounded-full px-2.5 py-1 text-[13px] font-semibold ${on ? "bg-[#3378F5] text-white" : "bg-white"}`}
    >
      {text}
    </span>
  );
}

/** The opened tip: a stack of applied edits, then three steps beside their buttons. */
export function StackTipSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  return (
    <DialogPrimitive.Root open={open} onOpenChange={(o) => !o && onClose()}>
      <DialogPrimitive.Portal>
        <DialogPrimitive.Overlay className="fixed inset-0 z-40 bg-black/30" />
        <DialogPrimitive.Content className="fixed inset-x-0 bottom-0 z-50 mx-auto max-h-[92dvh] w-full max-w-[480px] overflow-y-auto rounded-t-[14px] bg-white px-5 pb-7 pt-2 outline-none sm:bottom-auto sm:top-1/2 sm:-translate-y-1/2 sm:rounded-2xl">
          <div className="mx-auto h-[5px] w-9 rounded-full bg-[#D1D1D6]" aria-hidden />
          <div className="mt-2 flex items-center justify-between">
            <DialogPrimitive.Title className="text-[22px] font-bold">
              Stack Multiple Edits
            </DialogPrimitive.Title>
            <DialogPrimitive.Close className="min-h-11 px-1 text-[17px] font-semibold text-[#2A6CE8]">
              Done
            </DialogPrimitive.Close>
          </div>

          <div className="mt-4 flex items-center gap-[18px] rounded-2xl bg-[#F2F2F4] p-[18px]">
            <div className="relative h-[130px] w-[104px] shrink-0" aria-hidden>
              <div className="absolute left-4 top-0 h-[110px] w-[88px] rounded-xl bg-[#DCE6FB]" />
              <div className="absolute left-2 top-2.5 h-[110px] w-[88px] rounded-xl bg-[#BCD0F8]" />
              <div className="absolute left-0 top-5 flex h-[110px] w-[88px] items-center justify-center rounded-xl bg-[#3378F5]">
                <User className="size-10 text-white" strokeWidth={1.6} />
              </div>
            </div>
            <div className="flex min-w-0 flex-col gap-1.5">
              <span className="text-[12px] font-semibold uppercase tracking-wide text-[#6C6C70]">
                Your photo so far
              </span>
              <Chip text="1 · Retouch" />
              <Chip text="2 · Hair colors" />
              <Chip text="3 · Eye colors" on />
            </div>
          </div>

          <DialogPrimitive.Description className="mt-[18px] text-[15px] leading-relaxed text-[#3A3A3F]">
            Edits pile up instead of replacing each other. Each Apply adds one more layer to your
            photo.
          </DialogPrimitive.Description>

          <ol className="mt-[18px] flex flex-col gap-3.5">
            <Row n={1} bold="Tap Apply" rest=" to keep a look.">
              <ApplyPill big />
            </Row>
            <Row
              n={2}
              bold="Open another tool"
              rest=" from the tray. It starts from your edited photo."
            >
              <IconBox big>
                <Palette className={icon} />
              </IconBox>
              <IconBox big>
                <Eye className={icon} />
              </IconBox>
            </Row>
            <Row n={3} bold="Undo or redo" rest=" at the top of the editor, one step at a time.">
              <IconBox big round>
                <Undo2 className={icon} />
              </IconBox>
              <IconBox big round>
                <Redo2 className={icon} />
              </IconBox>
            </Row>
          </ol>

          <p className="mt-[18px] flex min-h-11 items-center gap-2.5 rounded-xl bg-[#EEF8F0] px-3.5 text-[14px] text-[#1C5A2E]">
            <Check className="size-4 text-[#1E7A3A]" strokeWidth={2.6} aria-hidden />
            Saved automatically to the Edits tab.
          </p>
        </DialogPrimitive.Content>
      </DialogPrimitive.Portal>
    </DialogPrimitive.Root>
  );
}
