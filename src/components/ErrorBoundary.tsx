"use client";

import React from "react";
import { PageError } from "@/components/common/PageStatus";

interface Props { children: React.ReactNode; }
interface State { hasError: boolean; }

export class ErrorBoundary extends React.Component<Props, State> {
  state: State = { hasError: false };
  static getDerivedStateFromError() { return { hasError: true }; }
  componentDidCatch(error: Error) { console.error(error); }
  render() {
    if (this.state.hasError) {
      return <PageError reset={() => this.setState({ hasError: false })} />;
    }
    return this.props.children;
  }
}
