package rataforo;

use v5.24;
use utf8;
use common::sense;
use warnings qw(FATAL utf8);
use Switch qw(Perl6);
use charnames qw( :full :short );
use Data::Dumper qw(Dumper);
$Data::Dumper::Sortkeys = 1;
use lib '.';
use controller;
use output;
#use Plack::Request;
use CGI::PSGI qw( -utf8 );
use CGI::Cookie;
use Encode;
use Try::Tiny;

my ( $status, $headers, $data );

my $app = sub {

	my ($env) = @_;

	$status  = 200;
	$headers = [];
	$data;

	my @trace;
	$env->{trace} = \@trace;

	given ( $env->{PATH_INFO} ) {
		when m!^/[^/]*! {
			$data = &dispatch($env);
		}
		default {
			$status = 404;
			$data   = &error404($env);
		}
	}

	my %headers_hash = @{$headers};
	unless ( exists $headers_hash{'Content-Type'} ) {
		&set_header( 'Content-Type' => 'text/html; charset=utf-8' );
	}

	my $utf8_data = encode_utf8($data);

	return [ $status, $headers, [$utf8_data] ];

};

sub dispatch {

	my ($env) = @_;

	my $data;

	$env->{PATH_INFO} = '/index' if $env->{PATH_INFO} eq '/';

	my $req     = CGI::PSGI->new($env);
	my $session = {};

	my $cookies = CGI::Cookie->parse( $env->{HTTP_COOKIE} );
	if ( $cookies->{session_id}->{value} ) {
		$session->{session_id} = $cookies->{session_id}->{value}->[0];
	}

	my $c = controller->new( $env, $req, $session );

	my ( $method, @params ) = eval {
		my @parts = split '/', $env->{PATH_INFO};
		shift @parts;
		if ( exists &{"controller::$parts[0]_$parts[1]"} ) {
			return ( join('_', shift(@parts), shift(@parts) ), @parts);
		}
		return ( shift(@parts), @parts );
	};

	if ( exists &{"controller::$method"} ) {

		$data = try { $c->$method(@params); }
		catch {
			my ($e) = split / /;
			exists( &{"controller::$e"} ) ? $c->$e(@params) : &error_handler( $c, $_ );
		};

		my $file = $c->{d}->{template} // $method;

		if ( !defined($data) ) {
			my $out = output->new();
			$data = $out->template( filename => $file, data => $c->{d} );
		}
		elsif ( ref($data) eq 'HASH' ) {
			if ( $data->{redirect} ) {
				$status  = 302;
				$headers = [ Location => $data->{redirect} ];
				$data    = "Location: $data->{redirect}";
			}
			elsif ( $data->{text} ) {
				$status  = $data->{status} // 200;
				$headers = [ 'Content-Type' => 'text/plain' ];
				$data    = $data->{text};
			}
			else {
				my $out = output->new();
				$data = $out->template( filename => $file, data => $data );
			}
		}

		if ( $c->{session}->{session_id} ) {
			$c->{m}->touch_session( $c->{session} );
			&save_session( $c->{session}->{session_id} );
		}

	}
	else {
		$data = &error404( { method => $method, params => \@params } );
	}

	return $data;

}

# set or replace a header
sub set_header {

	my ( $key, $value ) = @_;

	push @{$headers}, ( $key => $value );

}

sub index {

	&set_header( 'Content-Type', 'text/plain' );

	return Dumper( \@_ );

}

sub save_session {

	my ($sid) = @_;

	my $c = CGI::Cookie->new(
		-name    => 'session_id',
		-value   => $sid,
		-expires => '+1M',
	);

	&set_header( 'Set-Cookie', $c->as_string );

}

# errors from the controller which have a message for the user, anything else is still a 500
sub error_handler {

	my ( $c, $error ) = @_;

	my ($e) = split / /, $error;

	die $error if $c->lp($e) eq $e;

	$c->error($e);
	$c->{d}->{template} = 'error';

	return;

}

sub error404 {

	my $dump = Dumper( \@_ );
	$status = 404;
	return "<html><body><h1>404 Not Found</h1><pre>$dump</pre></body></html>\n";

}

sub error500 {

	my $dump = Dumper( \@_ );
	$status = 500;
	return "<html><body><h1>500 Internal Server Error</h1><pre>$dump</pre></body></html>\n";

}

