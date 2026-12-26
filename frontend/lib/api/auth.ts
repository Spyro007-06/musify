import { apiClient } from './client';
import {
  AuthResponseData,
  RefreshResponseData,
  CsrfResponseData,
  LoginCredentials,
  SignupCredentials,
  PasswordReset,
} from '@/types/auth';
import { User } from '@/types/user';
import { ApiResponse } from '@/types/api';

export const authApi = {
  getCsrfToken: async (): Promise<ApiResponse<CsrfResponseData>> => {
    return apiClient.get<CsrfResponseData>('/auth/csrf', {
      requiresAuth: false,
      requiresCsrf: false,
    });
  },

  signup: async (data: SignupCredentials): Promise<ApiResponse<AuthResponseData>> => {
    return apiClient.post<AuthResponseData>('/auth/signup', data, {
      requiresAuth: false,
    });
  },

  login: async (data: LoginCredentials): Promise<ApiResponse<AuthResponseData>> => {
    return apiClient.post<AuthResponseData>('/auth/login', data, {
      requiresAuth: false,
    });
  },

  /** Emails a code for a new password. The answer is the same for an address without an account. */
  forgotPassword: async (email: string): Promise<ApiResponse<void>> => {
    return apiClient.post<void>('/auth/forgot-password', { email }, {
      requiresAuth: false,
    });
  },

  /** The right code gives a token for `resetPassword`. */
  verifyResetCode: async (email: string, code: string): Promise<ApiResponse<{ resetToken: string }>> => {
    return apiClient.post<{ resetToken: string }>('/auth/verify-reset-code', { email, code }, {
      requiresAuth: false,
    });
  },

  resetPassword: async (data: PasswordReset): Promise<ApiResponse<AuthResponseData>> => {
    return apiClient.post<AuthResponseData>('/auth/new-password', data, {
      requiresAuth: false,
    });
  },

  logout: async (refreshToken?: string): Promise<ApiResponse<void>> => {
    return apiClient.post<void>('/auth/logout', refreshToken ? { refreshToken } : undefined);
  },

  refresh: async (refreshToken?: string): Promise<ApiResponse<RefreshResponseData>> => {
    return apiClient.post<RefreshResponseData>(
      '/auth/refresh',
      refreshToken ? { refreshToken } : undefined,
      { requiresAuth: false }
    );
  },

  getCurrentUser: async (): Promise<ApiResponse<User>> => {
    return apiClient.get<User>('/auth/me');
  },
};
