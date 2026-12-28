"use client";

import { FormEvent, useMemo, useState } from "react";
import type { ReactNode } from "react";
import { AlertCircle, CheckCircle2, Send } from "lucide-react";
import SectionTitle from "./SectionTitle";

type FormState = {
  name: string;
  identity: string;
  contact: string;
  city: string;
  idea: string;
};

const initialState: FormState = {
  name: "",
  identity: "",
  contact: "",
  city: "",
  idea: ""
};

const identities = ["球友", "球馆", "社团", "品牌", "投资合作"];

export default function BetaForm() {
  const [form, setForm] = useState<FormState>(initialState);
  const [touched, setTouched] = useState<Record<string, boolean>>({});
  const [submitted, setSubmitted] = useState(false);

  const errors = useMemo(() => {
    const next: Partial<Record<keyof FormState, string>> = {};
    if (!form.name.trim()) next.name = "请填写姓名";
    if (!form.identity) next.identity = "请选择身份";
    if (!form.contact.trim()) next.contact = "请填写联系方式";
    if (!form.city.trim()) next.city = "请填写所在城市";
    if (form.idea.trim().length < 8) next.idea = "请至少填写 8 个字";
    return next;
  }, [form]);

  const updateField = (field: keyof FormState, value: string) => {
    setForm((current) => ({ ...current, [field]: value }));
    setSubmitted(false);
  };

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setTouched({
      name: true,
      identity: true,
      contact: true,
      city: true,
      idea: true
    });

    if (Object.keys(errors).length > 0) return;

    setSubmitted(true);
    setForm(initialState);
    setTouched({});
  };

  const showError = (field: keyof FormState) => touched[field] && errors[field];

  return (
    <section id="beta" className="bg-white section-pad">
      <div className="section-container grid gap-12 lg:grid-cols-[0.86fr_1.14fr] lg:items-start">
        <SectionTitle
          title="申请加入 Kwils 内测。"
          subtitle="告诉我们你的身份、城市和想探索的场景。当前表单只做本地提交反馈，不会假装已经写入服务器。"
        />

        <form
          onSubmit={handleSubmit}
          className="rounded-[34px] border border-black/[0.06] bg-[#f5f5f7] p-5 md:p-8"
          noValidate
        >
          <div className="grid gap-5 md:grid-cols-2">
            <Field label="姓名" error={showError("name") || undefined}>
              <input
                value={form.name}
                onBlur={() => setTouched((current) => ({ ...current, name: true }))}
                onChange={(event) => updateField("name", event.target.value)}
                aria-invalid={Boolean(showError("name"))}
                placeholder="你的姓名"
                className="w-full rounded-2xl border border-black/10 bg-white px-4 py-3.5 text-ink outline-none transition focus:border-sport focus:bg-white"
              />
            </Field>

            <Field label="身份" error={showError("identity") || undefined}>
              <select
                value={form.identity}
                onBlur={() => setTouched((current) => ({ ...current, identity: true }))}
                onChange={(event) => updateField("identity", event.target.value)}
                aria-invalid={Boolean(showError("identity"))}
                className="w-full rounded-2xl border border-black/10 bg-white px-4 py-3.5 text-ink outline-none transition focus:border-sport focus:bg-white"
              >
                <option value="">请选择</option>
                {identities.map((identity) => (
                  <option key={identity} value={identity}>
                    {identity}
                  </option>
                ))}
              </select>
            </Field>

            <Field label="联系方式" error={showError("contact") || undefined}>
              <input
                value={form.contact}
                onBlur={() => setTouched((current) => ({ ...current, contact: true }))}
                onChange={(event) => updateField("contact", event.target.value)}
                aria-invalid={Boolean(showError("contact"))}
                placeholder="微信 / 手机 / 邮箱"
                className="w-full rounded-2xl border border-black/10 bg-white px-4 py-3.5 text-ink outline-none transition focus:border-sport focus:bg-white"
              />
            </Field>

            <Field label="所在城市" error={showError("city") || undefined}>
              <input
                value={form.city}
                onBlur={() => setTouched((current) => ({ ...current, city: true }))}
                onChange={(event) => updateField("city", event.target.value)}
                aria-invalid={Boolean(showError("city"))}
                placeholder="例如：上海"
                className="w-full rounded-2xl border border-black/10 bg-white px-4 py-3.5 text-ink outline-none transition focus:border-sport focus:bg-white"
              />
            </Field>
          </div>

          <Field label="合作或内测想法" error={showError("idea") || undefined} className="mt-5">
            <textarea
              value={form.idea}
              onBlur={() => setTouched((current) => ({ ...current, idea: true }))}
              onChange={(event) => updateField("idea", event.target.value)}
              aria-invalid={Boolean(showError("idea"))}
              placeholder="例如：希望在球馆试点智能录像，或想参加 AI 高光内测。"
              rows={5}
              className="w-full resize-none rounded-2xl border border-black/10 bg-white px-4 py-3.5 text-ink outline-none transition focus:border-sport focus:bg-white"
            />
          </Field>

          {submitted ? (
            <div className="mt-5 flex items-center gap-3 rounded-2xl bg-mint/[0.12] p-4 text-sm font-semibold text-night">
              <CheckCircle2 className="size-5 text-mint" />
              表单校验通过。当前为本地反馈演示，尚未发送到服务器。
            </div>
          ) : null}

          <button
            type="submit"
            className="mt-6 inline-flex w-full items-center justify-center gap-2 rounded-2xl bg-night px-6 py-4 text-base font-semibold text-white transition hover:bg-sport active:scale-[0.99]"
          >
            提交申请
            <Send className="size-4" />
          </button>
        </form>
      </div>
    </section>
  );
}

function Field({
  label,
  error,
  className = "",
  children
}: {
  label: string;
  error?: string;
  className?: string;
  children: ReactNode;
}) {
  return (
    <label className={`block ${className}`}>
      <span className="mb-2 block text-sm font-semibold text-ink">{label}</span>
      {children}
      {error ? (
        <span className="mt-2 flex items-center gap-1.5 text-xs font-semibold text-highlight">
          <AlertCircle className="size-3.5" />
          {error}
        </span>
      ) : null}
    </label>
  );
}
