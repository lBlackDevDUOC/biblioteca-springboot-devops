package cl.triskeledu.common.exception;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.authentication.DisabledException;
import org.springframework.security.authentication.LockedException;
import org.springframework.security.authentication.InsufficientAuthenticationException;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Pruebas del manejo de errores de autenticación: un login fallido debe
 * responder 401 con el motivo real, no 500.
 */
class GlobalExceptionHandlerTest {

    private GlobalExceptionHandler handler;
    private MockHttpServletRequest request;

    @BeforeEach
    void setUp() {
        handler = new GlobalExceptionHandler();
        request = new MockHttpServletRequest("POST", "/api/v1/auth/login");
    }

    // Login fallido
    @Test
    void credencialesInvalidasResponden401ConElMotivo() {
        ResponseEntity<ApiError> respuesta =
                handler.handleLoginFallido(new BadCredentialsException("Credenciales inválidas"), request);

        assertEquals(HttpStatus.UNAUTHORIZED, respuesta.getStatusCode());
        assertNotNull(respuesta.getBody());
        assertEquals(401, respuesta.getBody().getStatus());
        assertEquals("Credenciales inválidas", respuesta.getBody().getMessage());
        assertEquals("/api/v1/auth/login", respuesta.getBody().getPath());
        assertNotNull(respuesta.getBody().getTimestamp());
    }

    @Test
    void cuentaDesactivadaResponde401() {
        ResponseEntity<ApiError> respuesta =
                handler.handleLoginFallido(new DisabledException("La cuenta está desactivada."), request);

        assertEquals(HttpStatus.UNAUTHORIZED, respuesta.getStatusCode());
        assertEquals("La cuenta está desactivada.", respuesta.getBody().getMessage());
    }

    @Test
    void cuentaBloqueadaResponde401() {
        ResponseEntity<ApiError> respuesta =
                handler.handleLoginFallido(new LockedException("La cuenta está bloqueada."), request);

        assertEquals(HttpStatus.UNAUTHORIZED, respuesta.getStatusCode());
        assertEquals("La cuenta está bloqueada.", respuesta.getBody().getMessage());
    }

    // Token ausente o inválido
    @Test
    void tokenAusenteResponde401ConMensajeGenerico() {
        ResponseEntity<ApiError> respuesta =
                handler.handleAuthentication(new InsufficientAuthenticationException("sin token"), request);

        assertEquals(HttpStatus.UNAUTHORIZED, respuesta.getStatusCode());
        assertTrue(respuesta.getBody().getMessage().contains("token JWT"));
    }
}
